/// App-wide tunables. Centralising these keeps the "magic numbers" that govern
/// real-time performance and image quality in one reviewable place.
class AppConstants {
  AppConstants._();

  /// Short build identifier shown in the camera debug readout, so we can confirm
  /// which APK is actually installed. Bump on each diagnostic build.
  static const String buildTag = 'diag4';

  /// Master switch for the temporary on-screen detection debug readout.
  static const bool showDetectionDebug = true;

  // ── Real-time edge detection ───────────────────────────────────────
  /// Minimum gap between two processed camera frames. ~150 ms ≈ 6–7 FPS, the
  /// sweet spot where the overlay feels live but the CV work never causes jank.
  static const Duration frameThrottle = Duration(milliseconds: 150);

  /// A detected quad must cover at least this fraction of the frame area to be
  /// accepted — rejects tiny spurious contours (logos, text blocks).
  static const double minQuadAreaRatio = 0.15;

  /// How "still" the quad must be (max corner travel, normalised 0..1) across
  /// consecutive frames before auto-capture fires.
  static const double autoCaptureStability = 0.02;

  /// Number of consecutive stable frames required before auto-capture.
  static const int autoCaptureStableFrames = 8;

  /// Hands-free auto-capture only fires once the detected document fills at
  /// least this fraction of the frame — "page size confirmed" (stops it firing
  /// on a small, far-away page). Higher than [minQuadAreaRatio] (mere detection).
  static const double autoCaptureMinAreaRatio = 0.25;

  /// Minimum focus score (variance of the Laplacian over the document region)
  /// before auto-capture fires — "text clarity confirmed". A blurry/out-of-focus
  /// frame scores low and is held back. DEVICE-TUNABLE: raise for stricter
  /// sharpness, lower if a known-sharp page won't trigger on your camera.
  static const double autoCaptureMinSharpness = 60.0;

  /// On an auto-capture, the re-detected quad on the full still must cover at
  /// least this fraction of the image to SKIP the manual edit screen. Below it,
  /// we open the editor so the user can fix a low-confidence crop.
  static const double autoCropMinAreaRatio = 0.30;

  // ── Image processing ──────────────────────────────────────────────
  /// Window radius (px) for the adaptive-threshold integral pass. Larger =
  /// smoother but slower; ~1/8 of the short edge is a good default.
  static const int adaptiveThresholdWindow = 25;

  /// Constant C subtracted from the local mean in adaptive thresholding.
  /// Higher C = more aggressive at killing background, risks eating thin glyphs.
  static const double adaptiveThresholdC = 12.0;

  /// JPEG quality for saved processed pages (PDF-bound, so keep it high).
  static const int exportJpegQuality = 92;

  // ── Storage ───────────────────────────────────────────────────────
  static const String pagesSubDir = 'scanner_pages';
  static const String pdfSubDir = 'scanner_pdfs';
  static const String metadataBox = 'documents_box';
}
