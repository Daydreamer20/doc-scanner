import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';

import '../../../../core/errors/exceptions.dart';

/// Approach **(b)** — the turnkey native scanner. Google ML Kit drives the whole
/// capture → auto-edge → crop → enhance flow in a polished native UI and hands
/// back ready-to-use JPEG paths (and optionally a PDF).
///
/// Trade-off vs the custom OpenCV pipeline:
///   • ML Kit  → fastest to production, best-in-class detection, ZERO UI to build,
///               but Android-only and unbrandable (you cannot white-label the UI).
///   • OpenCV  → full control over UI, filters, and brand; cross-platform; the
///               path you take when the scanner IS the product.
///
/// iOS note: ML Kit's document scanner is Android-only. On iOS, wire the same
/// repository method to Apple's VisionKit `VNDocumentCameraViewController` via a
/// small platform channel — equivalent turnkey experience.
abstract class MlKitScannerDataSource {
  /// Returns the file paths of the captured/processed page images.
  Future<List<String>> scan({int pageLimit});
}

class MlKitScannerDataSourceImpl implements MlKitScannerDataSource {
  const MlKitScannerDataSourceImpl();

  @override
  Future<List<String>> scan({int pageLimit = 20}) async {
    try {
      final scanner = DocumentScanner(
        options: DocumentScannerOptions(
          documentFormat: DocumentFormat.jpeg, // we assemble our own PDF later
          mode: ScannerMode.full, // capture + edit + filters
          pageLimit: pageLimit,
          isGalleryImport: true, // let users pull from photos too
        ),
      );
      final result = await scanner.scanDocument();
      await scanner.close();
      return result.images; // absolute file paths
    } catch (e) {
      throw ProcessingException('ML Kit scan failed: $e');
    }
  }
}
