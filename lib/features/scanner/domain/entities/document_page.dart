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

  /// What the UI should actually display: processed if we have it, else raw.
  String get displayPath => processedImagePath ?? originalImagePath;

  DocumentPage copyWith({
    String? processedImagePath,
    Quadrilateral? corners,
    FilterType? filter,
    int? order,
  }) {
    return DocumentPage(
      id: id,
      originalImagePath: originalImagePath,
      processedImagePath: processedImagePath ?? this.processedImagePath,
      corners: corners ?? this.corners,
      filter: filter ?? this.filter,
      order: order ?? this.order,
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
      ];
}
