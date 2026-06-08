import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/exceptions.dart';
import '../../../../core/utils/image_utils.dart';
import '../../domain/entities/document_page.dart';
import '../../domain/entities/quadrilateral.dart';

/// Perspective correction (OpenCV) + the enhancement filter pipeline (pure-Dart
/// `image` package, run in an isolate so the UI thread never stutters).
abstract class ImageProcessingDataSource {
  Future<String> warp(String imagePath, Quadrilateral corners, String outPath);
  Future<String> enhance(String imagePath, FilterType filter, String outPath);

  /// Generate one small preview per [FilterType] for the carousel, written into
  /// [dir]. Returns a `filter → path` map. Cheap: downscales once, applies all
  /// filters to that single small base.
  Future<Map<FilterType, String>> generateThumbnails(
    String imagePath,
    String dir,
  );
}

class ImageProcessingDataSourceImpl implements ImageProcessingDataSource {
  const ImageProcessingDataSourceImpl();

  // ── Perspective warp ──────────────────────────────────────────────
  /// Maps the four source corners onto a fronto-parallel rectangle whose size
  /// comes from [Quadrilateral.destinationSize] (max of opposing edges), then
  /// applies the homography.
  ///
  /// We use OpenCV's *async* warp where available so this heavy, full-resolution
  /// op runs on a native worker thread — no Dart isolate needed because the Mat
  /// handles never cross the Dart isolate boundary.
  @override
  Future<String> warp(
    String imagePath,
    Quadrilateral corners,
    String outPath,
  ) async {
    final src = cv.imread(imagePath, flags: cv.IMREAD_COLOR);
    if (src.isEmpty) {
      src.dispose();
      throw const ProcessingException('Could not read image for warp.');
    }
    try {
      final dst = corners.destinationSize();
      final natW = dst.width.round().clamp(1, 12000);
      final natH = dst.height.round().clamp(1, 12000);
      // Auto page-size: snap to the nearest standard paper aspect (A4 / Letter /
      // Legal / Square) when the detected shape is close, so scans come out at
      // clean proportions. Odd shapes (receipts, cards) keep their natural aspect.
      final (dw, dh) = _snapToPaperSize(natW, natH);

      // Source order MUST match destination order: TL, TR, BR, BL.
      final srcPts = cv.VecPoint2f.fromList([
        cv.Point2f(corners.topLeft.x, corners.topLeft.y),
        cv.Point2f(corners.topRight.x, corners.topRight.y),
        cv.Point2f(corners.bottomRight.x, corners.bottomRight.y),
        cv.Point2f(corners.bottomLeft.x, corners.bottomLeft.y),
      ]);
      final dstPts = cv.VecPoint2f.fromList([
        cv.Point2f(0, 0),
        cv.Point2f((dw - 1).toDouble(), 0),
        cv.Point2f((dw - 1).toDouble(), (dh - 1).toDouble()),
        cv.Point2f(0, (dh - 1).toDouble()),
      ]);

      // 3×3 homography H such that  dst ≈ H · src  (in homogeneous coords).
      final h = cv.getPerspectiveTransform2f(srcPts, dstPts);
      final warped = cv.warpPerspective(src, h, (dw, dh));

      final ok = cv.imwrite(outPath, warped);

      srcPts.dispose();
      dstPts.dispose();
      h.dispose();
      warped.dispose();

      if (!ok) throw const ProcessingException('imwrite(warp) failed.');
      return outPath;
    } catch (e) {
      throw ProcessingException('Warp failed: $e');
    } finally {
      src.dispose();
    }
  }

  // ── Enhancement filters ───────────────────────────────────────────
  /// Offloads the pixel work to a background isolate via [Isolate.run]. The
  /// request carries only primitives + the enum index, so it is trivially
  /// sendable; the isolate reads the input file, writes the output file, and
  /// returns just the path — big buffers never cross the port.
  @override
  Future<String> enhance(
    String imagePath,
    FilterType filter,
    String outPath,
  ) async {
    try {
      final req = _EnhanceRequest(
        inputPath: imagePath,
        outPath: outPath,
        filterIndex: filter.index,
        window: AppConstants.adaptiveThresholdWindow,
        c: AppConstants.adaptiveThresholdC,
        jpegQuality: AppConstants.exportJpegQuality,
      );
      return await Isolate.run(() => _enhanceWorker(req));
    } catch (e) {
      throw ProcessingException('Enhance failed: $e');
    }
  }

  // ── Filter-carousel thumbnails ────────────────────────────────────
  @override
  Future<Map<FilterType, String>> generateThumbnails(
    String imagePath,
    String dir,
  ) async {
    try {
      // Token derived from the source filename → re-entering the edit screen
      // for the same capture overwrites the same files (free caching).
      final name = imagePath.split(Platform.pathSeparator).last;
      final token =
          name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;

      final req = _ThumbRequest(
        inputPath: imagePath,
        dir: dir,
        token: token,
        width: 600, // preview width — used for both the carousel chip AND the
        //              live full-image filter preview on the edit screen.
        c: AppConstants.adaptiveThresholdC,
      );
      final raw = await Isolate.run(() => _thumbnailsWorker(req));
      // int index → FilterType on the way out of the isolate.
      return raw.map((k, v) => MapEntry(FilterType.values[k], v));
    } catch (e) {
      throw ProcessingException('Thumbnail generation failed: $e');
    }
  }
}

/// Plain data carried into the isolate (all fields sendable).
class _EnhanceRequest {
  const _EnhanceRequest({
    required this.inputPath,
    required this.outPath,
    required this.filterIndex,
    required this.window,
    required this.c,
    required this.jpegQuality,
  });
  final String inputPath;
  final String outPath;
  final int filterIndex;
  final int window;
  final double c;
  final int jpegQuality;
}

/// TOP-LEVEL so it can run in an isolate. Touches NO Flutter/plugin code —
/// only `dart:io` + the pure-Dart `image` package — which is exactly why this
/// pipeline is isolate-safe.
String _enhanceWorker(_EnhanceRequest r) {
  final bytes = File(r.inputPath).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const ProcessingException('decodeImage returned null.');
  }

  final filter = FilterType.values[r.filterIndex];
  final result = _applyFilter(decoded, filter, r.window, r.c);

  final outBytes = img.encodeJpg(result, quality: r.jpegQuality);
  File(r.outPath).writeAsBytesSync(outBytes);
  return r.outPath;
}

/// 3×3 unsharp (sharpen) kernel reused by several filters.
const _sharpenKernel = <int>[0, -1, 0, -1, 5, -1, 0, -1, 0];

/// The single source of truth for what each filter DOES — shared by the full-res
/// enhance worker and the preview worker so a tweak shows up identically in the
/// carousel chip, the live edit preview, and the final page.
img.Image _applyFilter(img.Image src, FilterType filter, int window, double c) {
  switch (filter) {
    case FilterType.original:
      return src;

    case FilterType.auto:
      // Auto-enhance: stretch the histogram to full range (auto-levels), gently
      // lift brightness + saturation, then sharpen. A strong, safe default that
      // cleans up most documents without over-processing.
      final leveled = img.normalize(src, min: 0, max: 255);
      final adjusted = img.adjustColor(
        leveled,
        brightness: 1.03,
        saturation: 1.08,
      );
      return img.convolution(adjusted, filter: _sharpenKernel, div: 1, offset: 0);

    case FilterType.magicColor:
      // Punchier "document colour": brighten the background toward white, lift
      // contrast + saturation, then unsharp. (True CLAHE lives in OpenCV's
      // cv.createCLAHE; this stays pure-Dart so it runs in the isolate.)
      final adjusted = img.adjustColor(
        src,
        contrast: 1.35,
        brightness: 1.08,
        saturation: 1.18,
      );
      return img.convolution(adjusted, filter: _sharpenKernel, div: 1, offset: 0);

    case FilterType.grayscale:
      return img.grayscale(src);

    case FilterType.blackAndWhite:
      // Light blur first to denoise paper texture / JPEG noise, so the adaptive
      // threshold yields clean glyphs instead of speckle.
      final denoised = img.gaussianBlur(src, radius: 1);
      return _adaptiveThreshold(denoised, window, c);
  }
}

/// Snap a warped page's pixel dimensions to the nearest STANDARD paper aspect
/// (A4 / Letter / Legal / Square) when the detected shape is within ~6% — so
/// near-rectangular documents come out at clean proportions. Anything else
/// (receipts, ID cards, odd crops) keeps its natural aspect. Orientation-aware.
(int, int) _snapToPaperSize(int w, int h) {
  // Short/long ratios (<= 1), so orientation doesn't matter.
  const standards = <double>[
    1 / 1.41421356, // A4 / ISO 216  ≈ 0.7071
    8.5 / 11.0, //     US Letter     ≈ 0.7727
    8.5 / 14.0, //     US Legal      ≈ 0.6071
    1.0, //            Square
  ];
  final shortSide = w < h ? w : h;
  final longSide = w < h ? h : w;
  if (longSide == 0) return (w, h);
  final ratio = shortSide / longSide;

  var best = ratio;
  var bestDiff = double.infinity;
  for (final s in standards) {
    final d = (ratio - s).abs();
    if (d < bestDiff) {
      bestDiff = d;
      best = s;
    }
  }
  if (bestDiff > 0.06) return (w, h); // not close to any standard → keep natural

  final newShort = (longSide * best).round().clamp(1, 12000);
  return w < h ? (newShort, h) : (h, newShort);
}

/// Request carried into the thumbnail isolate (all fields sendable).
class _ThumbRequest {
  const _ThumbRequest({
    required this.inputPath,
    required this.dir,
    required this.token,
    required this.width,
    required this.c,
  });
  final String inputPath;
  final String dir;
  final String token;
  final int width;
  final double c;
}

/// TOP-LEVEL isolate entrypoint. Downscales ONCE, then applies every filter to
/// that small base — the chip shows the LOOK, not the exact crop, so we skip the
/// (expensive) warp here entirely. Returns `filterIndex → path` (int keys are
/// trivially sendable across the port).
Map<int, String> _thumbnailsWorker(_ThumbRequest r) {
  final decoded = img.decodeImage(File(r.inputPath).readAsBytesSync());
  if (decoded == null) {
    throw const ProcessingException('decodeImage returned null.');
  }
  final base = img.copyResize(decoded, width: r.width);

  // Adaptive-threshold window must scale with the (small) thumbnail, or B&W
  // turns to mush — a window tuned for 3000px is far too large at 220px.
  final window = (base.width / 28).round().clamp(3, 40);

  final out = <int, String>{};
  for (final f in FilterType.values) {
    final thumb = _applyFilter(base, f, window, r.c);
    final bytes = img.encodeJpg(thumb, quality: 78);
    final path =
        '${r.dir}${Platform.pathSeparator}thumb_${r.token}_${f.index}.jpg';
    File(path).writeAsBytesSync(bytes);
    out[f.index] = path;
  }
  return out;
}

/// Adaptive (local-mean) thresholding via an integral image — O(N) regardless
/// of window size.
///
/// WHY adaptive over global Otsu? Otsu picks ONE threshold from the whole
/// histogram; it is fast and ideal under flat, even lighting. But a phone photo
/// of a page almost always has a brightness gradient (a shadow from the hand, a
/// lamp on one side). A single global cut then turns the dark corner solid black
/// or the bright corner blown-out white. Adaptive thresholding compares each
/// pixel to the mean of its OWN neighbourhood, so the gradient cancels out and
/// text stays crisp edge-to-edge. The cost is the per-pixel local mean — which
/// the integral image makes free.
img.Image _adaptiveThreshold(img.Image source, int radius, double c) {
  final gray = img.grayscale(source);
  final w = gray.width;
  final h = gray.height;

  // Pull luma into a tight buffer once (Pixel accessors are slow in a hot loop).
  final luma = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      luma[y * w + x] = gray.getPixel(x, y).r.toInt();
    }
  }

  final integral = ImageUtils.integralImage(luma, w, h);
  final stride = w + 1;
  final out = img.Image(width: w, height: h);

  for (var y = 0; y < h; y++) {
    final y0 = (y - radius).clamp(0, h - 1);
    final y1 = (y + radius).clamp(0, h - 1);
    for (var x = 0; x < w; x++) {
      final x0 = (x - radius).clamp(0, w - 1);
      final x1 = (x + radius).clamp(0, w - 1);

      final count = (x1 - x0 + 1) * (y1 - y0 + 1);
      final sum = ImageUtils.windowSum(integral, stride, x0, y0, x1, y1);
      final mean = sum / count;

      // Foreground if brighter than the local mean minus C. Text (dark) thus
      // becomes 0, paper (bright) becomes 255.
      final v = luma[y * w + x] > (mean - c) ? 255 : 0;
      out.setPixelRgb(x, y, v, v, v);
    }
  }
  return out;
}
