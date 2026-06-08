import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/document_page.dart';
import '../entities/quadrilateral.dart';
import '../repositories/scanner_repository.dart';

/// De-skew a captured image: warp the detected/edited [corners] onto a
/// fronto-parallel rectangle, snapped to [WarpPerspectiveParams.paperSize] and
/// rotated by [WarpPerspectiveParams.quarterTurns]. Returns the corrected path.
class WarpPerspective implements UseCase<String, WarpPerspectiveParams> {
  const WarpPerspective(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, String>> call(WarpPerspectiveParams p) =>
      _repo.warpPerspective(
        imagePath: p.imagePath,
        corners: p.corners,
        quarterTurns: p.quarterTurns,
        paperSize: p.paperSize,
      );
}

class WarpPerspectiveParams extends Equatable {
  const WarpPerspectiveParams({
    required this.imagePath,
    required this.corners,
    this.quarterTurns = 0,
    this.paperSize = PaperSize.auto,
  });
  final String imagePath;
  final Quadrilateral corners;
  final int quarterTurns;
  final PaperSize paperSize;

  @override
  List<Object?> get props => [imagePath, corners, quarterTurns, paperSize];
}
