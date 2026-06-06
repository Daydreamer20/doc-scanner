import 'dart:typed_data';

import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/usecases/usecase.dart';
import '../entities/quadrilateral.dart';
import '../repositories/scanner_repository.dart';

/// Find the document outline in one camera frame. Called on the throttled
/// frame stream, so it must stay cheap and never throw across the isolate edge.
class DetectEdges implements UseCase<Quadrilateral, DetectEdgesParams> {
  const DetectEdges(this._repo);
  final ScannerRepository _repo;

  @override
  Future<Either<Failure, Quadrilateral>> call(DetectEdgesParams p) =>
      _repo.detectEdges(luma: p.luma, width: p.width, height: p.height);
}

class DetectEdgesParams extends Equatable {
  const DetectEdgesParams({
    required this.luma,
    required this.width,
    required this.height,
  });

  /// Single-channel 8-bit luminance buffer (camera Y-plane).
  final Uint8List luma;
  final int width;
  final int height;

  @override
  List<Object?> get props => [luma, width, height];
}
