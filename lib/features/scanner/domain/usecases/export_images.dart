import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/export_options.dart';
import '../entities/scanned_document.dart';
import '../repositories/scanner_repository.dart';

/// Export the document's pages as JPG images at the chosen quality. Returns the
/// ordered image paths (one per page).
class ExportImages implements UseCase<List<String>, ExportImagesParams> {
  const ExportImages(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, List<String>>> call(ExportImagesParams p) =>
      _repo.exportImages(p.document, quality: p.quality);
}

class ExportImagesParams extends Equatable {
  const ExportImagesParams({
    required this.document,
    this.quality = ExportQuality.regular,
  });
  final ScannedDocument document;
  final ExportQuality quality;

  @override
  List<Object?> get props => [document, quality];
}
