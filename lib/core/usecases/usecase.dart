import 'package:dartz/dartz.dart';
import 'package:equatable/equatable.dart';

import '../errors/failures.dart';

/// Every interaction the UI can trigger is modelled as a use case with a single
/// [call] method, so the presentation layer depends on small, intention-revealing
/// objects (`DetectEdges`, `WarpPerspective`, …) rather than a fat repository.
///
/// * [T]      — the success value (right side of the Either).
/// * [Params] — an immutable input bundle (use [NoParams] when there is none).
abstract class UseCase<T, Params> {
  Future<Either<Failure, T>> call(Params params);
}

/// Sentinel for use cases that take no arguments.
class NoParams extends Equatable {
  const NoParams();
  @override
  List<Object?> get props => [];
}
