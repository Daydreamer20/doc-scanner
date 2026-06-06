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

class ScannerState extends Equatable {
  const ScannerState({
    this.status = ScannerStatus.initial,
    this.detectedQuad,
    this.frameWidth = 0,
    this.frameHeight = 0,
    this.isStable = false,
    this.autoCapture = false,
    this.pages = const [],
    this.capturedPath,
    this.initialQuad,
    this.filterThumbnails = const {},
    this.exportedPdfPath,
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

  /// The quad has held still long enough to auto-capture / show "hold steady ✓".
  final bool isStable;
  final bool autoCapture;

  /// Finished pages accumulated this session.
  final List<DocumentPage> pages;

  /// Full-res still awaiting confirmation on the edit screen, + its detected
  /// quad (in the still's pixel space).
  final String? capturedPath;
  final Quadrilateral? initialQuad;

  /// `filter → thumbnail path` for the edit-screen carousel (empty until the
  /// background generation finishes).
  final Map<FilterType, String> filterThumbnails;

  /// Set once [ExportRequested] succeeds — the page opens the share sheet.
  final String? exportedPdfPath;

  final Failure? failure;

  bool get hasDocumentInView => detectedQuad != null;

  ScannerState copyWith({
    ScannerStatus? status,
    Quadrilateral? detectedQuad,
    bool clearQuad = false,
    int? frameWidth,
    int? frameHeight,
    bool? isStable,
    bool? autoCapture,
    List<DocumentPage>? pages,
    String? capturedPath,
    bool clearCaptured = false,
    Quadrilateral? initialQuad,
    bool clearInitialQuad = false,
    Map<FilterType, String>? filterThumbnails,
    String? exportedPdfPath,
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
      exportedPdfPath: exportedPdfPath ?? this.exportedPdfPath,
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
        autoCapture,
        pages,
        capturedPath,
        initialQuad,
        filterThumbnails,
        exportedPdfPath,
        failure,
      ];
}
