import 'package:dartz/dartz.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../repositories/scanner_repository.dart';

/// Detect the document outline on a captured full-res still (used to decide
/// whether auto-crop can skip the manual edit screen). [Params] is the path.
class DetectEdgesInFile implements UseCase<FileDetection, String> {
  const DetectEdgesInFile(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, FileDetection>> call(String imagePath) =>
      _repo.detectEdgesInFile(imagePath);
}
