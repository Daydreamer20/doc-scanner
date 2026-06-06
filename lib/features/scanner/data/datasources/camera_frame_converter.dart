import 'dart:typed_data';

import 'package:camera/camera.dart';

/// A platform-independent grayscale frame ready for edge detection.
class LumaFrame {
  const LumaFrame(this.bytes, this.width, this.height);

  /// Single-channel 8-bit luminance, tightly packed (`width * height` bytes,
  /// no row padding).
  final Uint8List bytes;
  final int width;
  final int height;
}

/// Converts a [CameraImage] from the stream into a tightly-packed luminance
/// buffer. This is the ONLY place that knows about the two platform formats —
/// everything downstream just sees `LumaFrame`.
///
/// Why luminance and not RGB? Edge detection only needs brightness, and on
/// Android the Y-plane of YUV420 IS the luminance image — so we get grayscale
/// essentially for free, skipping a full colour-space conversion every frame.
class CameraFrameConverter {
  const CameraFrameConverter();

  LumaFrame convert(CameraImage image) {
    switch (image.format.group) {
      case ImageFormatGroup.yuv420:
        return _fromYuv420(image);
      case ImageFormatGroup.bgra8888:
        return _fromBgra8888(image);
      default:
        // nv21 / jpeg / unknown — fall back to treating plane 0 as luma.
        return _fromYuv420(image);
    }
  }

  /// ANDROID. Plane 0 of YUV420 is luma. We must honour `bytesPerRow`, which is
  /// frequently larger than `width` for hardware-alignment reasons; copying it
  /// blindly would shear the image diagonally.
  LumaFrame _fromYuv420(CameraImage image) {
    final w = image.width;
    final h = image.height;
    final plane = image.planes[0];
    final src = plane.bytes;
    final rowStride = plane.bytesPerRow;
    final pixelStride = plane.pixelStrideOrOne(); // Y-plane stride, see helper

    final out = Uint8List(w * h);
    var o = 0;
    for (var y = 0; y < h; y++) {
      var rowStart = y * rowStride;
      for (var x = 0; x < w; x++) {
        out[o++] = src[rowStart + x * pixelStride];
      }
    }
    return LumaFrame(out, w, h);
  }

  /// iOS. BGRA8888: 4 bytes/pixel in B,G,R,A order. Collapse to Rec.601 luma.
  LumaFrame _fromBgra8888(CameraImage image) {
    final w = image.width;
    final h = image.height;
    final plane = image.planes[0];
    final src = plane.bytes;
    final rowStride = plane.bytesPerRow;

    final out = Uint8List(w * h);
    var o = 0;
    for (var y = 0; y < h; y++) {
      var i = y * rowStride;
      for (var x = 0; x < w; x++) {
        final b = src[i];
        final g = src[i + 1];
        final r = src[i + 2];
        out[o++] = (0.299 * r + 0.587 * g + 0.114 * b).round();
        i += 4;
      }
    }
    return LumaFrame(out, w, h);
  }
}

/// `Plane.bytesPerPixel` is nullable on the camera plugin; for the Y-plane it is
/// 1 on every device we've seen, but default defensively.
extension on Plane {
  int pixelStrideOrOne() => bytesPerPixel ?? 1;
}
