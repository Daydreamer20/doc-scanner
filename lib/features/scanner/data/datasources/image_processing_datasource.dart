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
  Future<String> warp(
    String imagePath,
    Quadrilateral corners,
    String outPath, {
    int quarterTurns,
    PaperSize paperSize,
  });
  Future<String> enhance(String imagePath, FilterType filter, String outPath);

  /// Generate one small preview per [FilterType] for the carousel, written into
  /// [dir]. Returns a `filter → path` map. Cheap: downscales once, applies all
  /// filters to that single small base.
  Future<Map<FilterType, String>> generateThumbnails(
    String imagePath,
    String dir,
  );

  /// Re-encode [imagePath] for export: downscale so the longest edge is at most
  /// [maxDimension], then JPEG-encode at [jpegQuality]. Powers the Image/Word
  /// export quality presets. Runs in an isolate.
  Future<String> prepareForExport(
    String imagePath,
    int maxDimension,
    int jpegQuality,
    String outPath,
  );

  /// Stack [imagePaths] vertically (each scaled to a common width) on a white
  /// page and write a single JPG — used to place an ID card's front + back on
  /// one page. Runs in an isolate.
  Future<String> composeVertical(List<String> imagePaths, String outPath);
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
    String outPath, {
    int quarterTurns = 0,
    PaperSize paperSize = PaperSize.auto,
  }) async {
    final src = cv.imread(imagePath, flags: cv.IMREAD_COLOR);
    if (src.isEmpty) {
      src.dispose();
      throw const ProcessingException('Could not read image for warp.');
    }
    try {
      final dst = corners.destinationSize();
      final natW = dst.width.round().clamp(1, 12000);
      final natH = dst.height.round().clamp(1, 12000);
      // Page-size snap (chosen on the edit screen): PaperSize.auto snaps to the
      // nearest standard aspect when close; .original keeps natural; a specific
      // size forces that aspect ratio. Keeps scans at clean proportions.
      final (dw, dh) = _snapToPaperSize(natW, natH, paperSize);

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

      // Optional clockwise rotation chosen on the edit screen — baked into the
      // output pixels so every consumer (PDF, OCR, gallery) sees it upright.
      final turns = ((quarterTurns % 4) + 4) % 4;
      final toWrite = turns == 0 ? warped : cv.rotate(warped, _rotateCode(turns));

      final ok = cv.imwrite(outPath, toWrite);

      srcPts.dispose();
      dstPts.dispose();
      h.dispose();
      if (!identical(toWrite, warped)) toWrite.dispose();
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

  @override
  Future<String> prepareForExport(
    String imagePath,
    int maxDimension,
    int jpegQuality,
    String outPath,
  ) async {
    try {
      final req = _ExportPrepRequest(
        inputPath: imagePath,
        outPath: outPath,
        maxDimension: maxDimension,
        jpegQuality: jpegQuality,
      );
      return await Isolate.run(() => _exportPrepWorker(req));
    } catch (e) {
      throw ProcessingException('Export prepare failed: $e');
    }
  }

  @override
  Future<String> composeVertical(
    List<String> imagePaths,
    String outPath,
  ) async {
    try {
      final req = _ComposeRequest(inputPaths: imagePaths, outPath: outPath);
      return await Isolate.run(() => _composeWorker(req));
    } catch (e) {
      throw ProcessingException('Compose failed: $e');
    }
  }
}

/// Plain data for the compose isolate.
class _ComposeRequest {
  const _ComposeRequest({required this.inputPaths, required this.outPath});
  final List<String> inputPaths;
  final String outPath;
}

/// TOP-LEVEL isolate entrypoint: stack images vertically, centred, on a white
/// A4-portrait-width canvas with even margins. Returns the output path.
String _composeWorker(_ComposeRequest r) {
  const canvasWidth = 1654; // ~A4 width @ 200 DPI
  const margin = 48;
  const contentWidth = canvasWidth - margin * 2;

  final scaled = <img.Image>[];
  for (final p in r.inputPaths) {
    final decoded = img.decodeImage(File(p).readAsBytesSync());
    if (decoded != null) {
      scaled.add(img.copyResize(decoded, width: contentWidth));
    }
  }
  if (scaled.isEmpty) {
    throw const ProcessingException('No images to compose.');
  }

  var totalHeight = margin;
  for (final s in scaled) {
    totalHeight += s.height + margin;
  }

  final canvas = img.Image(width: canvasWidth, height: totalHeight);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));

  var y = margin;
  for (final s in scaled) {
    img.compositeImage(canvas, s, dstX: margin, dstY: y);
    y += s.height + margin;
  }

  File(r.outPath).writeAsBytesSync(
    img.encodeJpg(canvas, quality: AppConstants.exportJpegQuality),
  );
  return r.outPath;
}

/// Plain data for the export-prep isolate.
class _ExportPrepRequest {
  const _ExportPrepRequest({
    required this.inputPath,
    required this.outPath,
    required this.maxDimension,
    required this.jpegQuality,
  });
  final String inputPath;
  final String outPath;
  final int maxDimension;
  final int jpegQuality;
}

/// TOP-LEVEL isolate entrypoint: downscale to the longest-edge cap, JPEG-encode.
String _exportPrepWorker(_ExportPrepRequest r) {
  final decoded = img.decodeImage(File(r.inputPath).readAsBytesSync());
  if (decoded == null) {
    throw const ProcessingException('decodeImage returned null.');
  }
  final longest =
      decoded.width > decoded.height ? decoded.width : decoded.height;
  final out = longest > r.maxDimension
      ? img.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? r.maxDimension : null,
          height: decoded.height > decoded.width ? r.maxDimension : null,
        )
      : decoded;
  File(r.outPath).writeAsBytesSync(img.encodeJpg(out, quality: r.jpegQuality));
  return r.outPath;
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
  final decoded0 = img.decodeImage(bytes);
  if (decoded0 == null) {
    throw const ProcessingException('decodeImage returned null.');
  }

  // Cap the working resolution. The colour filters run a pure-Dart 3×3
  // convolution (sharpen); at a full ~12 MP warp that is many seconds of work
  // on a phone — long enough to look like a frozen "loading" screen. ~2600 px on
  // the long edge is still ~215 DPI for A4, so text stays crisp while the filter
  // runs several× faster.
  const maxSide = 2600;
  final longest = decoded0.width > decoded0.height
      ? decoded0.width
      : decoded0.height;
  final decoded = longest > maxSide
      ? img.copyResize(
          decoded0,
          width: decoded0.width >= decoded0.height ? maxSide : null,
          height: decoded0.height > decoded0.width ? maxSide : null,
        )
      : decoded0;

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

/// OpenCV rotate code for 1–3 clockwise quarter turns.
int _rotateCode(int turns) => switch (turns) {
      1 => cv.ROTATE_90_CLOCKWISE,
      2 => cv.ROTATE_180,
      _ => cv.ROTATE_90_COUNTERCLOCKWISE, // turns == 3
    };

/// Short/long aspect ratios (<= 1) per standard size, so orientation is handled
/// by snapping the SHORT side to `long * ratio`.
const _paperRatios = <PaperSize, double>{
  PaperSize.a4: 1 / 1.41421356, //     ≈ 0.7071  (ISO 216)
  PaperSize.letter: 8.5 / 11.0, //     ≈ 0.7727
  PaperSize.legal: 8.5 / 14.0, //      ≈ 0.6071
};

/// Snap a warped page's pixel dimensions to a standard paper aspect:
///   • [PaperSize.original] → keep the natural detected aspect (no snap);
///   • [PaperSize.auto]     → snap to the nearest standard (incl. Square) ONLY
///                            when within ~6%, else keep natural;
///   • A4 / Letter / Legal  → force that exact aspect ratio.
/// Orientation-aware: the long side is preserved, the short side is recomputed.
(int, int) _snapToPaperSize(int w, int h, PaperSize size) {
  if (size == PaperSize.original) return (w, h);

  final shortSide = w < h ? w : h;
  final longSide = w < h ? h : w;
  if (longSide == 0) return (w, h);
  final ratio = shortSide / longSide;

  final double target;
  if (size == PaperSize.auto) {
    // Nearest of the standards (plus Square), within tolerance.
    const standards = <double>[
      1 / 1.41421356, // A4
      8.5 / 11.0, //     Letter
      8.5 / 14.0, //     Legal
      1.0, //            Square
    ];
    var best = ratio;
    var bestDiff = double.infinity;
    for (final s in standards) {
      final d = (ratio - s).abs();
      if (d < bestDiff) {
        bestDiff = d;
        best = s;
      }
    }
    if (bestDiff > 0.06) return (w, h); // not close to any standard → natural
    target = best;
  } else {
    target = _paperRatios[size]!; // forced aspect
  }

  final newShort = (longSide * target).round().clamp(1, 12000);
  return w < h ? (newShort, longSide) : (longSide, newShort);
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
