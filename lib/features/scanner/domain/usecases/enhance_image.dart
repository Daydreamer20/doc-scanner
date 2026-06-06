import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/document_page.dart';
import '../repositories/scanner_repository.dart';

/// Apply one of the [FilterType] looks to a (already warped) image.
class EnhanceImage implements UseCase<String, EnhanceImageParams> {
  const EnhanceImage(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, String>> call(EnhanceImageParams p) =>
      _repo.enhanceImage(imagePath: p.imagePath, filter: p.filter);
}

class EnhanceImageParams extends Equatable {
  const EnhanceImageParams({required this.imagePath, required this.filter});
  final String imagePath;
  final FilterType filter;

  @override
  List<Object?> get props => [imagePath, filter];
}
