import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/scanned_document.dart';
import '../repositories/scanner_repository.dart';

/// Assemble the document's ordered pages into a shareable PDF — optionally
/// searchable (OCR'd invisible text layer).
class ExportPdf implements UseCase<String, ExportPdfParams> {
  const ExportPdf(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, String>> call(ExportPdfParams p) =>
      _repo.exportPdf(p.document, searchable: p.searchable);
}

class ExportPdfParams extends Equatable {
  const ExportPdfParams({required this.document, this.searchable = false});
  final ScannedDocument document;
  final bool searchable;

  @override
  List<Object?> get props => [document, searchable];
}
