import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/export_options.dart';
import '../entities/scanned_document.dart';
import '../repositories/scanner_repository.dart';

/// Export the document as a Word (.docx) file at the chosen quality. Returns its
/// path.
class ExportWord implements UseCase<String, ExportWordParams> {
  const ExportWord(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, String>> call(ExportWordParams p) =>
      _repo.exportWord(p.document, quality: p.quality);
}

class ExportWordParams extends Equatable {
  const ExportWordParams({
    required this.document,
    this.quality = ExportQuality.regular,
  });
  final ScannedDocument document;
  final ExportQuality quality;

  @override
  List<Object?> get props => [document, quality];
}
