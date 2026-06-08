part of 'scanner_bloc.dart';

/// All UI-originated intents. The camera lifecycle (controller open/close) stays
/// in the widget; the bloc only receives already-converted, plugin-free data —
/// keeping it pure and unit-testable.
sealed class ScannerEvent extends Equatable {
  const ScannerEvent();
  @override
  List<Object?> get props => [];
}

/// Camera is up; move to the live-detection state.
class ScannerStarted extends ScannerEvent {
  const ScannerStarted();
}

/// One luminance frame off the camera stream. High-frequency — this event is
/// throttled (~6 FPS) AND droppable, so frames arriving while a detection is
/// still running are discarded rather than queued.
class CameraFrameReceived extends ScannerEvent {
  const CameraFrameReceived({
    required this.luma,
    required this.width,
    required this.height,
  });
  final Uint8List luma;
  final int width;
  final int height;

  @override
  List<Object?> get props => [width, height, luma.length];
}

/// Toggle hands-free auto-capture.
class AutoCaptureToggled extends ScannerEvent {
  const AutoCaptureToggled(this.enabled);
  final bool enabled;
  @override
  List<Object?> get props => [enabled];
}

/// The widget called `takePicture()` and here is the full-res still. The bloc
/// re-detects edges on it and then EITHER auto-crops (when [wasAuto] and the
/// detection is confident) or hands off to the manual edit screen.
class StillCaptured extends ScannerEvent {
  const StillCaptured(this.imagePath, {required this.wasAuto});
  final String imagePath;

  /// True when this capture was triggered hands-free by auto-capture — the
  /// signal that the user wants the fully automatic flow.
  final bool wasAuto;

  @override
  List<Object?> get props => [imagePath, wasAuto];
}

/// User confirmed (possibly hand-adjusted) corners + a filter on the edit
/// screen. Bloc warps, enhances, and appends the finished page.
class CornersConfirmed extends ScannerEvent {
  const CornersConfirmed({
    required this.imagePath,
    required this.corners,
    required this.filter,
    this.quarterTurns = 0,
    this.paperSize = PaperSize.auto,
  });
  final String imagePath;
  final Quadrilateral corners;
  final FilterType filter;
  final int quarterTurns;
  final PaperSize paperSize;
  @override
  List<Object?> get props => [imagePath, corners, filter, quarterTurns, paperSize];
}

/// Build the four filter-preview thumbnails for the still now on the edit
/// screen. Fire-and-forget; updates [ScannerState.filterThumbnails] when ready.
class ThumbnailsRequested extends ScannerEvent {
  const ThumbnailsRequested(this.imagePath);
  final String imagePath;
  @override
  List<Object?> get props => [imagePath];
}

/// Re-edit an EXISTING page from the review screen: re-warp from its original
/// capture with (possibly) new corners + filter, then REPLACE it in place
/// (preserving id + order).
class PageReEdited extends ScannerEvent {
  const PageReEdited({
    required this.pageId,
    required this.corners,
    required this.filter,
    this.quarterTurns = 0,
    this.paperSize = PaperSize.auto,
  });
  final String pageId;
  final Quadrilateral corners;
  final FilterType filter;
  final int quarterTurns;
  final PaperSize paperSize;
  @override
  List<Object?> get props => [pageId, corners, filter, quarterTurns, paperSize];
}

/// Two ID-card stills (front then back) captured in ID mode — auto-crop each and
/// compose them onto ONE page, then append it.
class IdScanCaptured extends ScannerEvent {
  const IdScanCaptured(this.frontPath, this.backPath);
  final String frontPath;
  final String backPath;
  @override
  List<Object?> get props => [frontPath, backPath];
}

/// Drag-reorder in the multi-page review screen.
class PagesReordered extends ScannerEvent {
  const PagesReordered(this.oldIndex, this.newIndex);
  final int oldIndex;
  final int newIndex;
  @override
  List<Object?> get props => [oldIndex, newIndex];
}

/// Build + share an export in [format] at [quality]. [searchable] embeds an OCR
/// text layer (PDF only).
class ExportRequested extends ScannerEvent {
  const ExportRequested(
    this.title, {
    this.format = ExportFormat.pdf,
    this.quality = ExportQuality.regular,
    this.searchable = false,
  });
  final String title;
  final ExportFormat format;
  final ExportQuality quality;
  final bool searchable;
  @override
  List<Object?> get props => [title, format, quality, searchable];
}

/// Start a fresh scan session.
class ScannerReset extends ScannerEvent {
  const ScannerReset();
}
