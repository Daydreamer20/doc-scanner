import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/document_page.dart';
import '../repositories/scanner_repository.dart';

/// Produce the four filter-preview thumbnails for a captured still. [Params] is
/// just the source image path.
class GenerateThumbnails implements UseCase<Map<FilterType, String>, String> {
  const GenerateThumbnails(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, Map<FilterType, String>>> call(String imagePath) =>
      _repo.generateThumbnails(imagePath);
}
