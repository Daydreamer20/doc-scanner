import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../repositories/scanner_repository.dart';

/// Persist the document's processed page images into the device photo gallery
/// (user-accessible storage). Returns how many images were saved.
class SaveToGallery implements UseCase<int, SaveToGalleryParams> {
  const SaveToGallery(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, int>> call(SaveToGalleryParams p) =>
      _repo.saveToGallery(p.imagePaths);
}

class SaveToGalleryParams extends Equatable {
  const SaveToGalleryParams(this.imagePaths);
  final List<String> imagePaths;

  @override
  List<Object?> get props => [imagePaths];
}
