import 'dart:typed_data';

import 'package:dartz/dartz.dart';

import '../../../../core/errors/exceptions.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/file_path_resolver.dart';
import '../../domain/entities/document_page.dart';
import '../../domain/entities/export_options.dart';
import '../../domain/entities/quadrilateral.dart';
import '../../domain/entities/scanned_document.dart';
import '../../domain/repositories/scanner_repository.dart';
import '../../domain/entities/ocr_element.dart';
import '../datasources/edge_detection_datasource.dart';
import '../datasources/gallery_datasource.dart';
import '../datasources/image_processing_datasource.dart';
import '../datasources/local_storage_datasource.dart';
import '../datasources/ocr_datasource.dart';
import '../datasources/pdf_datasource.dart';
import '../datasources/word_datasource.dart';
import '../models/scanned_document_model.dart';

/// THE BOUNDARY. Each method is wrapped in try/catch that converts low-level
/// [Exception]s from the data sources into typed [Failure]s on the LEFT of an
/// `Either`. Above this line, nothing ever `throw`s — errors are values.
class ScannerRepositoryImpl implements ScannerRepository {
  ScannerRepositoryImpl({
    required EdgeDetectionDataSource edgeDetection,
    required ImageProcessingDataSource imageProcessing,
    required PdfDataSource pdf,
    required OcrDataSource ocr,
    required LocalStorageDataSource storage,
    required GalleryDataSource gallery,
    required WordDataSource word,
    required FilePathResolver paths,
  })  : _edge = edgeDetection,
        _processing = imageProcessing,
        _pdf = pdf,
        _ocr = ocr,
        _storage = storage,
        _gallery = gallery,
        _word = word,
        _paths = paths;

  final EdgeDetectionDataSource _edge;
  final ImageProcessingDataSource _processing;
  final PdfDataSource _pdf;
  final OcrDataSource _ocr;
  final LocalStorageDataSource _storage;
  final GalleryDataSource _gallery;
  final WordDataSource _word;
  final FilePathResolver _paths;

  @override
  Future<Either<Failure, Quadrilateral>> detectEdges({
    required Uint8List luma,
    required int width,
    required int height,
  }) async {
    try {
      final (quad, debug) = _edge.detect(luma, width, height);
      // The diagnostic string rides along on the failure so the camera HUD can
      // show WHY no quad was found (contour count, largest area %, or an error).
      if (quad == null) return Left(EdgeDetectionFailure(debug));
      return Right(quad);
    } on EdgeDetectionException catch (e) {
      return Left(EdgeDetectionFailure(e.message));
    } catch (e) {
      return Left(EdgeDetectionFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, FileDetection>> detectEdgesInFile(
    String imagePath,
  ) async {
    try {
      final detection = _edge.detectInFile(imagePath);
      if (detection == null) return const Left(EdgeDetectionFailure());
      return Right(detection);
    } on EdgeDetectionException catch (e) {
      return Left(EdgeDetectionFailure(e.message));
    } catch (e) {
      return Left(EdgeDetectionFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> warpPerspective({
    required String imagePath,
    required Quadrilateral corners,
    int quarterTurns = 0,
    PaperSize paperSize = PaperSize.auto,
  }) async {
    try {
      final out = await _paths.newPagePath();
      final path = await _processing.warp(
        imagePath,
        corners,
        out,
        quarterTurns: quarterTurns,
        paperSize: paperSize,
      );
      return Right(path);
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } catch (e) {
      return Left(ProcessingFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> enhanceImage({
    required String imagePath,
    required FilterType filter,
  }) async {
    try {
      final out = await _paths.newPagePath();
      final path = await _processing.enhance(imagePath, filter, out);
      return Right(path);
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } catch (e) {
      return Left(ProcessingFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, Map<FilterType, String>>> generateThumbnails(
    String imagePath,
  ) async {
    try {
      final dir = await _paths.tempDirPath();
      final map = await _processing.generateThumbnails(imagePath, dir);
      return Right(map);
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } catch (e) {
      return Left(ProcessingFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> saveCapture(Uint8List bytes) async {
    try {
      final path = await _paths.newPagePath();
      final saved = await _storage.saveBytes(bytes, path);
      return Right(saved);
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> exportPdf(
    ScannedDocument document, {
    bool searchable = false,
  }) async {
    try {
      final out = await _paths.newPdfPath(document.title);

      if (!searchable) {
        return Right(await _pdf.buildPdf(document, out));
      }

      // OCR each page (resilient: a page that fails just gets no text layer).
      final ocrByPage = <String, List<OcrElement>>{};
      for (final page in document.orderedPages) {
        try {
          ocrByPage[page.id] = await _ocr.recognize(page.displayPath);
        } catch (e) {
          AppLogger.warning(
            'OCR failed for page ${page.id}; no text layer',
            error: e,
          );
          ocrByPage[page.id] = const [];
        }
      }

      try {
        return Right(await _pdf.buildSearchablePdf(document, ocrByPage, out));
      } catch (e) {
        // A font/overlay problem must not lose the export — fall back to a
        // plain (non-searchable) PDF so the user still gets their document.
        AppLogger.warning(
          'Searchable PDF build failed; using plain PDF',
          error: e,
        );
        return Right(await _pdf.buildPdf(document, out));
      }
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, List<String>>> exportImages(
    ScannedDocument document, {
    ExportQuality quality = ExportQuality.regular,
  }) async {
    try {
      final paths = <String>[];
      var i = 1;
      for (final page in document.orderedPages) {
        final out = await _paths.newExportPath(
          document.title,
          'jpg',
          suffix: 'p$i',
        );
        paths.add(
          await _processing.prepareForExport(
            page.displayPath,
            quality.maxDimension,
            quality.jpegQuality,
            out,
          ),
        );
        i++;
      }
      if (paths.isEmpty) return const Left(StorageFailure('No pages to export.'));
      return Right(paths);
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> exportWord(
    ScannedDocument document, {
    ExportQuality quality = ExportQuality.regular,
  }) async {
    try {
      // Downscale each page to a temp JPG at the chosen quality, then embed.
      final embedded = <String>[];
      for (final page in document.orderedPages) {
        final tmp = await _paths.newTempPath('jpg');
        embedded.add(
          await _processing.prepareForExport(
            page.displayPath,
            quality.maxDimension,
            quality.jpegQuality,
            tmp,
          ),
        );
      }
      final out = await _paths.newExportPath(document.title, 'docx');
      return Right(await _word.buildDocx(embedded, out));
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, String>> composeIdScan(
    String frontPath,
    String backPath,
  ) async {
    try {
      final cropped = <String>[];
      for (final src in [frontPath, backPath]) {
        // Auto-crop: detect → warp (keep the card's natural aspect, don't snap
        // to a paper size); fall back to the raw still if no card is detected.
        var toEnhance = src;
        final detection = _edge.detectInFile(src);
        if (detection != null) {
          final warpOut = await _paths.newPagePath();
          toEnhance = await _processing.warp(
            src,
            detection.corners,
            warpOut,
            paperSize: PaperSize.original,
          );
        }
        final enhanceOut = await _paths.newPagePath();
        cropped.add(
          await _processing.enhance(toEnhance, FilterType.auto, enhanceOut),
        );
      }
      final composedOut = await _paths.newPagePath();
      return Right(await _processing.composeVertical(cropped, composedOut));
    } on EdgeDetectionException catch (e) {
      return Left(EdgeDetectionFailure(e.message));
    } on ProcessingException catch (e) {
      return Left(ProcessingFailure(e.message));
    } catch (e) {
      return Left(ProcessingFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, int>> saveToGallery(List<String> imagePaths) async {
    try {
      var saved = 0;
      for (final path in imagePaths) {
        await _gallery.saveImage(path);
        saved++;
      }
      return Right(saved);
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, Unit>> saveDocument(ScannedDocument document) async {
    try {
      await _storage.putDocument(ScannedDocumentModel.fromEntity(document));
      return const Right(unit);
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, List<ScannedDocument>>> getDocuments() async {
    try {
      final docs = await _storage.getDocuments();
      return Right(docs);
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }

  @override
  Future<Either<Failure, Unit>> deleteDocument(String id) async {
    try {
      await _storage.deleteDocument(id);
      return const Right(unit);
    } on StorageException catch (e) {
      return Left(StorageFailure(e.message));
    } catch (e) {
      return Left(StorageFailure('Unexpected: $e'));
    }
  }
}
