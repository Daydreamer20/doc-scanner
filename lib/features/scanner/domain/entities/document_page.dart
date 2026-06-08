import 'package:equatable/equatable.dart';

import 'quadrilateral.dart';

/// The enhancement filters a page can carry. Kept in the domain because the
/// pipeline math and the UI carousel must agree on the exact set.
enum FilterType {
  /// Untouched (just perspective-corrected).
  original,

  /// Auto-enhance: histogram stretch + gentle colour lift + sharpen. The best
  /// general-purpose default for most documents.
  auto,

  /// Rec.601 luma. Smaller files, neutral look.
  grayscale,

  /// Adaptive-threshold binary — crisp text on pure white. The "scanned" look.
  blackAndWhite,

  /// Contrast + brightness + sharpen ("magic color") for photos/receipts.
  magicColor,
}

/// Output paper size the perspective-corrected page is snapped to. Chosen on the
/// edit screen. [auto] snaps to the nearest standard aspect when the crop is
/// close (else keeps natural); [original] never snaps; the rest force that ratio.
enum PaperSize {
  auto,
  original,
  a4,
  letter,
  legal,
}

/// One scanned page. It tracks BOTH the raw capture and the processed output
/// so the user can re-edit (re-crop, change filter) non-destructively.
class DocumentPage extends Equatable {
  const DocumentPage({
    required this.id,
    required this.originalImagePath,
    this.processedImagePath,
    this.corners,
    this.filter = FilterType.original,
    this.order = 0,
    this.quarterTurns = 0,
    this.paperSize = PaperSize.auto,
  });

  final String id;

  /// Full-resolution, un-warped capture as it came off the camera.
  final String originalImagePath;

  /// Perspective-corrected + filtered result. Null until processing completes.
  final String? processedImagePath;

  /// Detected/edited corners in the ORIGINAL image's pixel space.
  final Quadrilateral? corners;

  final FilterType filter;

  /// Position within the parent document (drives reorder UI).
  final int order;

  /// Clockwise 90° turns applied to the processed output (0–3). Set on the edit
  /// screen; baked into the processed image, so it is remembered across re-edits.
  final int quarterTurns;

  /// The standard paper size the warp output is snapped to (see [PaperSize]).
  final PaperSize paperSize;

  /// What the UI should actually display: processed if we have it, else raw.
  String get displayPath => processedImagePath ?? originalImagePath;

  DocumentPage copyWith({
    String? processedImagePath,
    Quadrilateral? corners,
    FilterType? filter,
    int? order,
    int? quarterTurns,
    PaperSize? paperSize,
  }) {
    return DocumentPage(
      id: id,
      originalImagePath: originalImagePath,
      processedImagePath: processedImagePath ?? this.processedImagePath,
      corners: corners ?? this.corners,
      filter: filter ?? this.filter,
      order: order ?? this.order,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      paperSize: paperSize ?? this.paperSize,
    );
  }

  @override
  List<Object?> get props => [
        id,
        originalImagePath,
        processedImagePath,
        corners,
        filter,
        order,
        quarterTurns,
        paperSize,
      ];
}
