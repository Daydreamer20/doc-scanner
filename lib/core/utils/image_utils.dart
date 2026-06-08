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

  /// Variance of the 4-neighbour discrete Laplacian over the inclusive window
  /// `(x0,y0)..(x1,y1)` of an 8-bit luma buffer — the canonical "is it in
  /// focus?" measure. A blurry frame has little high-frequency energy, so its
  /// Laplacian (a 2nd-derivative edge operator) is near-flat → LOW variance; a
  /// crisp, in-focus document is full of sharp edges → HIGH variance. Used to
  /// gate hands-free auto-capture on text clarity.
  ///
  /// Subsamples to ~250 points on the long edge so the cost is bounded no matter
  /// the frame resolution. Returns 0 for a degenerate/empty window.
  static double laplacianVariance(
    Uint8List luma,
    int width,
    int height,
    int x0,
    int y0,
    int x1,
    int y1,
  ) {
    // Keep the window 1px inside the image so the 4 neighbours always exist.
    final lo0 = x0.clamp(1, width - 2);
    final lo1 = y0.clamp(1, height - 2);
    final hi0 = x1.clamp(1, width - 2);
    final hi1 = y1.clamp(1, height - 2);
    if (hi0 <= lo0 || hi1 <= lo1) return 0;

    final longSide = (hi0 - lo0) > (hi1 - lo1) ? (hi0 - lo0) : (hi1 - lo1);
    final step = (longSide / 250).ceil().clamp(1, 8);

    var sum = 0.0;
    var sumSq = 0.0;
    var n = 0;
    for (var y = lo1; y <= hi1; y += step) {
      final row = y * width;
      for (var x = lo0; x <= hi0; x += step) {
        final lap = (luma[row + x - 1] +
                luma[row + x + 1] +
                luma[row - width + x] +
                luma[row + width + x] -
                (luma[row + x] << 2))
            .toDouble();
        sum += lap;
        sumSq += lap * lap;
        n++;
      }
    }
    if (n == 0) return 0;
    final mean = sum / n;
    return (sumSq / n) - (mean * mean);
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
