import 'dart:typed_data';

import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../entities/document_page.dart';
import '../entities/export_options.dart';
import '../entities/quadrilateral.dart';
import '../entities/scanned_document.dart';

/// A document detected on a full-resolution still: the ordered corners plus the
/// image dimensions they live in (so callers can compute the area ratio that
/// drives the auto-crop confidence decision).
typedef FileDetection = ({Quadrilateral corners, int width, int height});

/// The contract the domain depends on. It is expressed ENTIRELY in domain types
/// + `Either<Failure, T>`; it mentions no plugin, no `CameraImage`, no OpenCV
/// `Mat`. The data layer provides the concrete implementation — that is the
/// dependency rule in action (arrows point inward, toward this interface).
abstract class ScannerRepository {
  /// Detect the largest document quadrilateral in a single **grayscale/luma**
  /// frame buffer (the camera's Y-plane, already extracted by the data layer).
  /// Returns corners in that buffer's pixel space, or an [EdgeDetectionFailure].
  Future<Either<Failure, Quadrilateral>> detectEdges({
    required Uint8List luma,
    required int width,
    required int height,
  });

  /// Detect the document in a full-resolution still on disk. Returns the corners
  /// (in the still's pixel space) + its dimensions, or an [EdgeDetectionFailure]
  /// when nothing document-like is found.
  Future<Either<Failure, FileDetection>> detectEdgesInFile(String imagePath);

  /// Apply a homography from [corners] to a fronto-parallel rectangle and write
  /// the de-skewed crop to disk. The output is snapped to [paperSize] and rotated
  /// by [quarterTurns] (clockwise 90° steps). Returns the new file path.
  Future<Either<Failure, String>> warpPerspective({
    required String imagePath,
    required Quadrilateral corners,
    int quarterTurns = 0,
    PaperSize paperSize = PaperSize.auto,
  });

  /// Run the enhancement [filter] on [imagePath] and write the result. Returns
  /// the processed file path. Heavy pixel work runs in an isolate.
  Future<Either<Failure, String>> enhanceImage({
    required String imagePath,
    required FilterType filter,
  });

  /// Generate one small preview per [FilterType] for the edit-screen carousel.
  /// Returns a `filter → file path` map. Cheap + cached per source image.
  Future<Either<Failure, Map<FilterType, String>>> generateThumbnails(
    String imagePath,
  );

  /// Persist raw capture bytes (e.g. from `XFile`) to app-private storage.
  Future<Either<Failure, String>> saveCapture(Uint8List bytes);

  /// Assemble an ordered, multi-page PDF and return its path. When [searchable],
  /// each page is OCR'd and an invisible selectable text layer is embedded.
  Future<Either<Failure, String>> exportPdf(
    ScannedDocument document, {
    bool searchable = false,
  });

  /// Export each page as a JPG image at the given [quality]. Returns the ordered
  /// file paths (one per page) for sharing/saving.
  Future<Either<Failure, List<String>>> exportImages(
    ScannedDocument document, {
    ExportQuality quality = ExportQuality.regular,
  });

  /// Assemble the pages into a Word (.docx) document at the given [quality].
  /// Returns its path.
  Future<Either<Failure, String>> exportWord(
    ScannedDocument document, {
    ExportQuality quality = ExportQuality.regular,
  });

  /// Build a single "ID card" page from a [frontPath] and [backPath] still:
  /// auto-crop + enhance each, then stack them on one white page. Returns the
  /// composed page image path.
  Future<Either<Failure, String>> composeIdScan(
    String frontPath,
    String backPath,
  );

  /// Save the given processed page images to the device photo gallery
  /// (user-accessible storage). Returns how many were saved.
  Future<Either<Failure, int>> saveToGallery(List<String> imagePaths);

  // ── Gallery metadata persistence ──────────────────────────────────
  Future<Either<Failure, Unit>> saveDocument(ScannedDocument document);
  Future<Either<Failure, List<ScannedDocument>>> getDocuments();
  Future<Either<Failure, Unit>> deleteDocument(String id);
}
