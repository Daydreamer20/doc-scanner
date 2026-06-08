part of 'scanner_bloc.dart';

/// The pipeline stage. These map 1:1 onto the named states from the spec
/// (`ScannerInitial`, `CameraReady`, `Capturing`, `Processing`, `DocumentReady`,
/// `Exporting`, `Error`). We carry them as a status enum on ONE immutable state
/// + `copyWith` — the felangel-recommended pattern — because the live overlay
/// updates many times per second and minting a new state CLASS each frame would
/// be wasteful and make `BlocBuilder` filtering awkward. `EdgesDetected(quad)`
/// is represented by `status == cameraReady` with a non-null [detectedQuad].
enum ScannerStatus {
  initial,
  cameraReady,
  capturing,
  processing,
  documentReady,
  exporting,
  failure,
}

/// Why hands-free auto-capture is (not) firing — drives the on-screen coach mark
/// AND the trigger. Capture only happens at [ready]: a document is detected, big
/// enough ([CaptureReadiness.tooSmall] otherwise), steady ([notSteady]) AND in
/// focus ([blurry]). The order mirrors the guidance priority.
enum CaptureReadiness { noDocument, tooSmall, notSteady, blurry, ready }

class ScannerState extends Equatable {
  const ScannerState({
    this.status = ScannerStatus.initial,
    this.detectedQuad,
    this.frameWidth = 0,
    this.frameHeight = 0,
    this.isStable = false,
    this.readiness = CaptureReadiness.noDocument,
    this.sharpness = 0,
    this.debugInfo,
    this.autoCapture = false,
    this.pages = const [],
    this.capturedPath,
    this.initialQuad,
    this.filterThumbnails = const {},
    this.exportedFiles = const [],
    this.exportedFormat,
    this.failure,
  });

  final ScannerStatus status;

  /// Live document outline, in CAMERA-FRAME pixel space. Null when no document
  /// is in view (overlay hidden).
  final Quadrilateral? detectedQuad;

  /// Dimensions of the frame [detectedQuad] was measured in — the painter needs
  /// these to map image→preview coordinates.
  final int frameWidth;
  final int frameHeight;

  /// The quad has held still long enough (corner travel below threshold).
  final bool isStable;

  /// Full hands-free gate: detected + big enough + steady + sharp. Drives the
  /// coach mark and the auto-capture trigger.
  final CaptureReadiness readiness;

  /// Latest focus score (variance of Laplacian) of the document region — exposed
  /// for tuning/diagnostics.
  final double sharpness;

  /// Live detection diagnostic for the on-screen debug readout (frame size +
  /// contour count / largest area % / error). Temporary — aids field debugging.
  final String? debugInfo;

  final bool autoCapture;

  /// True only when every auto-capture precondition is met.
  bool get readyToCapture => readiness == CaptureReadiness.ready;

  /// Finished pages accumulated this session.
  final List<DocumentPage> pages;

  /// Full-res still awaiting confirmation on the edit screen, + its detected
  /// quad (in the still's pixel space).
  final String? capturedPath;
  final Quadrilateral? initialQuad;

  /// `filter → thumbnail path` for the edit-screen carousel (empty until the
  /// background generation finishes).
  final Map<FilterType, String> filterThumbnails;

  /// Set once an export succeeds — the review page opens the share sheet. For
  /// PDF/Word this is a single file; for Image it is one JPG per page.
  final List<String> exportedFiles;

  /// Which format [exportedFiles] are — picks the right share path.
  final ExportFormat? exportedFormat;

  final Failure? failure;

  bool get hasDocumentInView => detectedQuad != null;

  ScannerState copyWith({
    ScannerStatus? status,
    Quadrilateral? detectedQuad,
    bool clearQuad = false,
    int? frameWidth,
    int? frameHeight,
    bool? isStable,
    CaptureReadiness? readiness,
    double? sharpness,
    String? debugInfo,
    bool? autoCapture,
    List<DocumentPage>? pages,
    String? capturedPath,
    bool clearCaptured = false,
    Quadrilateral? initialQuad,
    bool clearInitialQuad = false,
    Map<FilterType, String>? filterThumbnails,
    List<String>? exportedFiles,
    ExportFormat? exportedFormat,
    Failure? failure,
    bool clearFailure = false,
  }) {
    return ScannerState(
      status: status ?? this.status,
      // `clearQuad` lets us distinguish "no change" from "explicitly null".
      detectedQuad: clearQuad ? null : (detectedQuad ?? this.detectedQuad),
      frameWidth: frameWidth ?? this.frameWidth,
      frameHeight: frameHeight ?? this.frameHeight,
      isStable: isStable ?? this.isStable,
      readiness: readiness ?? this.readiness,
      sharpness: sharpness ?? this.sharpness,
      debugInfo: debugInfo ?? this.debugInfo,
      autoCapture: autoCapture ?? this.autoCapture,
      pages: pages ?? this.pages,
      capturedPath: clearCaptured ? null : (capturedPath ?? this.capturedPath),
      initialQuad: (clearCaptured || clearInitialQuad)
          ? null
          : (initialQuad ?? this.initialQuad),
      // A new capture clears stale thumbnails too.
      filterThumbnails: clearCaptured
          ? const {}
          : (filterThumbnails ?? this.filterThumbnails),
      exportedFiles: exportedFiles ?? this.exportedFiles,
      exportedFormat: exportedFormat ?? this.exportedFormat,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }

  @override
  List<Object?> get props => [
        status,
        detectedQuad,
        frameWidth,
        frameHeight,
        isStable,
        readiness,
        sharpness,
        debugInfo,
        autoCapture,
        pages,
        capturedPath,
        initialQuad,
        filterThumbnails,
        exportedFiles,
        exportedFormat,
        failure,
      ];
}
