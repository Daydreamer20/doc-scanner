import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/quadrilateral.dart';
import '../repositories/scanner_repository.dart';

/// De-skew a captured image: warp the detected/edited [corners] onto a
/// fronto-parallel rectangle. Returns the path of the corrected image.
class WarpPerspective implements UseCase<String, WarpPerspectiveParams> {
  const WarpPerspective(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, String>> call(WarpPerspectiveParams p) =>
      _repo.warpPerspective(imagePath: p.imagePath, corners: p.corners);
}

class WarpPerspectiveParams extends Equatable {
  const WarpPerspectiveParams({required this.imagePath, required this.corners});
  final String imagePath;
  final Quadrilateral corners;

  @override
  List<Object?> get props => [imagePath, corners];
}
