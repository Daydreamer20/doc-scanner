import 'dart:typed_data';

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/exceptions.dart';
import '../../domain/entities/quadrilateral.dart';
import '../../domain/repositories/scanner_repository.dart'; // FileDetection typedef

/// OpenCV contour-based document detector (approach **a** in the spec).
///
/// ⚠️ opencv_dart's surface has shifted across releases (it was later renamed to
/// `dartcv4` + `opencv_core`). The ALGORITHM below is stable; if a specific
/// `cv.*` symbol fails to resolve, the fix is a rename, not a redesign.
abstract class EdgeDetectionDataSource {
  /// Detect on a live luma frame. Corners are in that frame's pixel space.
  Quadrilateral? detect(Uint8List luma, int width, int height);

  /// Detect on a full-resolution still on disk. Returns the corners **and** the
  /// image dimensions so callers can judge confidence by the quad's area ratio
  /// (powers the auto-crop "skip the edit screen" decision).
  FileDetection? detectInFile(String path);
}

class OpenCvEdgeDetectionDataSource implements EdgeDetectionDataSource {
  const OpenCvEdgeDetectionDataSource();

  /// Detection runs at this width; corners are scaled back up before returning.
  static const int _targetWidth = 480;

  @override
  Quadrilateral? detect(Uint8List luma, int width, int height) {
    cv.Mat? full;
    try {
      // Wrap the single-channel luma bytes as an OpenCV Mat (no colour copy).
      full = cv.Mat.fromList(height, width, cv.MatType.CV_8UC1, luma);
      return _detectInGray(full, width, height);
    } catch (e) {
      throw EdgeDetectionException('OpenCV detect failed: $e');
    } finally {
      full?.dispose();
    }
  }

  @override
  FileDetection? detectInFile(String path) {
    cv.Mat? gray;
    try {
      // IMREAD_GRAYSCALE decodes straight to a single-channel Mat — exactly the
      // input the contour pipeline wants, no cvtColor needed.
      gray = cv.imread(path, flags: cv.IMREAD_GRAYSCALE);
      if (gray.isEmpty) return null;
      final w = gray.cols;
      final h = gray.rows;
      final quad = _detectInGray(gray, w, h);
      if (quad == null) return null;
      return (corners: quad, width: w, height: h);
    } catch (e) {
      throw EdgeDetectionException('OpenCV detectInFile failed: $e');
    } finally {
      gray?.dispose();
    }
  }

  /// Shared pipeline: down-scale → blur → Canny → dilate → findContours → pick
  /// the largest convex quad. [full] is single-channel 8-bit; corners come back
  /// in [width]×[height] (full-input) pixel space.
  Quadrilateral? _detectInGray(cv.Mat full, int width, int height) {
    cv.Mat? small;
    cv.Mat? blurred;
    cv.Mat? edges;
    try {
      // Down-scale for speed; `scale` maps corners back afterwards.
      final scale = _targetWidth / width;
      const sw = _targetWidth;
      final sh = (height * scale).round();
      small = cv.resize(full, (sw, sh), interpolation: cv.INTER_AREA);

      // Blur suppresses paper texture / JPEG noise that would otherwise spawn
      // thousands of micro-contours.
      blurred = cv.gaussianBlur(small, (5, 5), 0);
      edges = cv.canny(blurred, 50, 150);

      // Dilate so a border broken by glare reconnects into one closed contour.
      final kernel = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));
      final closed = cv.dilate(edges, kernel);
      kernel.dispose();

      final (contours, _) = cv.findContours(
        closed,
        cv.RETR_EXTERNAL,
        cv.CHAIN_APPROX_SIMPLE,
      );
      closed.dispose();

      final frameArea = (sw * sh).toDouble();
      Quadrilateral? best;
      var bestArea = frameArea * AppConstants.minQuadAreaRatio;

      for (final c in contours) {
        final peri = cv.arcLength(c, true);
        // epsilon = 2% of perimeter turns a noisy outline into 4 clean corners.
        final approx = cv.approxPolyDP(c, 0.02 * peri, true);
        if (approx.length == 4 && cv.isContourConvex(approx)) {
          final area = cv.contourArea(approx);
          if (area > bestArea) {
            bestArea = area;
            final pts = approx
                .toList()
                .map((p) => PointD(p.x / scale, p.y / scale))
                .toList();
            best = Quadrilateral.fromUnordered(pts);
          }
        }
        approx.dispose();
      }
      contours.dispose();
      return best;
    } finally {
      small?.dispose();
      blurred?.dispose();
      edges?.dispose();
    }
  }
}
