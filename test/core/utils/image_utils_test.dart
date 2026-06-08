import 'dart:typed_data';

import 'package:doc_scanner/core/utils/image_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('integralImage + windowSum', () {
    // 2×2 image, row-major:
    //   (0,0)=1  (1,0)=2
    //   (0,1)=3  (1,1)=4
    final gray = Uint8List.fromList([1, 2, 3, 4]);
    const w = 2;
    const h = 2;
    final integral = ImageUtils.integralImage(gray, w, h);
    const stride = w + 1;

    test('full-image window sums all pixels', () {
      expect(ImageUtils.windowSum(integral, stride, 0, 0, 1, 1), 10);
    });

    test('single-pixel windows', () {
      expect(ImageUtils.windowSum(integral, stride, 0, 0, 0, 0), 1);
      expect(ImageUtils.windowSum(integral, stride, 1, 1, 1, 1), 4);
    });

    test('right column window (2 + 4)', () {
      expect(ImageUtils.windowSum(integral, stride, 1, 0, 1, 1), 6);
    });

    test('bottom row window (3 + 4)', () {
      expect(ImageUtils.windowSum(integral, stride, 0, 1, 1, 1), 7);
    });
  });

  group('laplacianVariance (auto-capture focus metric)', () {
    const w = 8;
    const h = 8;

    Uint8List flat(int v) => Uint8List(w * h)..fillRange(0, w * h, v);

    test('a flat field has no high-frequency energy → 0', () {
      expect(
        ImageUtils.laplacianVariance(flat(128), w, h, 0, 0, w - 1, h - 1),
        0,
      );
    });

    test('a sharp checkerboard scores far higher than a flat field', () {
      final checker = Uint8List(w * h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          checker[y * w + x] = (x + y).isEven ? 0 : 255;
        }
      }
      final flatVar =
          ImageUtils.laplacianVariance(flat(200), w, h, 0, 0, w - 1, h - 1);
      final sharpVar =
          ImageUtils.laplacianVariance(checker, w, h, 0, 0, w - 1, h - 1);
      expect(sharpVar, greaterThan(flatVar));
      expect(sharpVar, greaterThan(100000)); // ~1020² at every interior pixel
    });

    test('degenerate window returns 0 (no crash)', () {
      expect(ImageUtils.laplacianVariance(flat(50), w, h, 5, 5, 1, 1), 0);
    });
  });
}
