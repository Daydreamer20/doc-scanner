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
  /// Returns the quad (or null) PLUS a short diagnostic string for the on-screen
  /// debug readout — contour count, largest-contour area %, or an error.
  (Quadrilateral?, String) detect(Uint8List luma, int width, int height);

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
  (Quadrilateral?, String) detect(Uint8List luma, int width, int height) {
    cv.Mat? full;
    try {
      // Wrap the single-channel luma bytes as an OpenCV Mat (no colour copy).
      full = cv.Mat.fromList(height, width, cv.MatType.CV_8UC1, luma);
      return _detectInGray(full, width, height);
    } catch (e) {
      // Surface the error to the on-screen readout instead of throwing — so a
      // runtime OpenCV problem is visible, not silently "no document".
      final msg = e.toString();
      return (null, 'ERR ${msg.length > 48 ? msg.substring(0, 48) : msg}');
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
      final (quad, _) = _detectInGray(gray, w, h);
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
  (Quadrilateral?, String) _detectInGray(cv.Mat full, int width, int height) {
    cv.Mat? small;
    cv.Mat? blurred;
    cv.Mat? otsu;
    cv.Mat? edges;
    cv.Mat? kernel;
    cv.Mat? closed;
    try {
      // Down-scale for speed; `scale` maps corners back afterwards.
      final scale = _targetWidth / width;
      const sw = _targetWidth;
      final sh = (height * scale).round();
      small = cv.resize(full, (sw, sh), interpolation: cv.INTER_AREA);

      // Blur suppresses paper texture / JPEG noise that would otherwise spawn
      // thousands of micro-contours.
      blurred = cv.gaussianBlur(small, (5, 5), 0);

      // ADAPTIVE Canny: derive the hysteresis thresholds from the image's own
      // Otsu level instead of fixed 50/150. This is what lets the same code cope
      // with bright sun, dim indoor light, AND the low-contrast edge of white
      // paper on a pale desk — exactly the case fixed thresholds were missing.
      final (otsuLevel, otsuDst) = cv.threshold(
        blurred,
        0,
        255,
        cv.THRESH_BINARY | cv.THRESH_OTSU,
      );
      otsu = otsuDst;
      final high = otsuLevel.clamp(1.0, 255.0).toDouble();
      final low = high * 0.5;
      edges = cv.canny(blurred, low, high);

      // Morphological CLOSE bridges small breaks (glare, noise, faint segments)
      // in the page border so it forms ONE closed contour, not fragments.
      kernel = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
      closed = cv.morphologyEx(edges, cv.MORPH_CLOSE, kernel);

      final (contours, _) = cv.findContours(
        closed,
        cv.RETR_EXTERNAL,
        cv.CHAIN_APPROX_SIMPLE,
      );

      final frameArea = (sw * sh).toDouble();
      // Reject the whole-frame border (camera vignette/edge) masquerading as a
      // document; keep everything from the min ratio up to near-full-frame.
      final maxArea = frameArea * 0.97;
      Quadrilateral? best;
      var bestArea = frameArea * AppConstants.minQuadAreaRatio;
      var largest = 0.0; // biggest contour seen (diagnostic), even if rejected

      for (final c in contours) {
        final area = cv.contourArea(c);
        if (area > largest) largest = area;
        if (area <= bestArea || area > maxArea) continue;
        final pts = _quadPoints(c, scale);
        if (pts == null) continue;
        bestArea = area;
        best = Quadrilateral.fromUnordered(pts);
      }
      final count = contours.length;
      contours.dispose();

      final bigPct = (largest / frameArea * 100).round();
      final debug = best != null
          ? 'c=$count big=$bigPct% OK'
          : 'c=$count big=$bigPct% none';
      return (best, debug);
    } finally {
      small?.dispose();
      blurred?.dispose();
      otsu?.dispose();
      edges?.dispose();
      kernel?.dispose();
      closed?.dispose();
    }
  }

  /// Reduce a candidate contour to four document corners. PREFER the true
  /// quadrilateral — `approxPolyDP` at a few tolerances captures the real
  /// perspective trapezoid — and FALL BACK to the minimum-area rotated rectangle
  /// so a clearly-visible document is still detected even when its outline won't
  /// simplify to exactly four points (curled corner, slightly broken edge).
  /// Returns corners already mapped back to full-input pixel space, or null.
  List<PointD>? _quadPoints(cv.VecPoint c, double scale) {
    final peri = cv.arcLength(c, true);
    for (final eps in const [0.02, 0.03, 0.04]) {
      final approx = cv.approxPolyDP(c, eps * peri, true);
      final isQuad = approx.length == 4 && cv.isContourConvex(approx);
      if (isQuad) {
        final pts = approx
            .toList()
            .map((p) => PointD(p.x / scale, p.y / scale))
            .toList();
        approx.dispose();
        return pts;
      }
      approx.dispose();
    }
    // Fallback: the minimum-area rotated rectangle always yields four corners.
    final rect = cv.minAreaRect(c);
    final corners = rect.points;
    final pts = corners
        .toList()
        .map((p) => PointD(p.x / scale, p.y / scale))
        .toList();
    corners.dispose();
    rect.dispose();
    return pts.length == 4 ? pts : null;
  }
}
