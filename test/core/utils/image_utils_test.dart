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
}
