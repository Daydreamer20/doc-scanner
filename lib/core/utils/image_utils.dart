import 'dart:typed_data';

/// Pure-Dart pixel helpers with **no** Flutter or plugin imports, so they are
/// safe to call from inside an isolate and from the domain-adjacent layers.
class ImageUtils {
  ImageUtils._();

  /// Build a [summed-area table](https://en.wikipedia.org/wiki/Summed-area_table)
  /// (a.k.a. integral image) from an 8-bit grayscale buffer.
  ///
  /// `integral[(y+1)*(w+1) + (x+1)]` = sum of all pixels in the rectangle
  /// `(0,0)..(x,y)` inclusive. With it, the sum over ANY window is 4 array
  /// reads — which is what makes O(N) adaptive thresholding possible.
  ///
  /// Returns an `Int64List` because a full-HD frame can sum past 2³¹.
  static Int64List integralImage(Uint8List gray, int width, int height) {
    final stride = width + 1;
    final integral = Int64List(stride * (height + 1));
    for (var y = 0; y < height; y++) {
      var rowSum = 0;
      for (var x = 0; x < width; x++) {
        rowSum += gray[y * width + x];
        // value = pixel-row-running-sum + the cell directly above.
        integral[(y + 1) * stride + (x + 1)] =
            rowSum + integral[y * stride + (x + 1)];
      }
    }
    return integral;
  }

  /// Sum of grayscale values inside the inclusive window
  /// `(x0,y0)..(x1,y1)` using a prebuilt [integralImage]. Coordinates are
  /// assumed already clamped to `[0, width-1] × [0, height-1]`.
  static int windowSum(
    Int64List integral,
    int stride,
    int x0,
    int y0,
    int x1,
    int y1,
  ) {
    final a = integral[y0 * stride + x0];
    final b = integral[y0 * stride + (x1 + 1)];
    final c = integral[(y1 + 1) * stride + x0];
    final d = integral[(y1 + 1) * stride + (x1 + 1)];
    return (d - b - c + a).toInt();
  }
}
