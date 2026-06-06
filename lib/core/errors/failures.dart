import 'package:equatable/equatable.dart';

/// Base type for everything that can go wrong, expressed in the *domain's*
/// vocabulary. The presentation layer pattern-matches on these to render
/// user-facing messages — it never sees raw plugin exceptions.
///
/// Failures live on the LEFT of every `Either<Failure, T>` returned by the
/// repository, so an error is a normal value that flows up the layers rather
/// than an exception that unwinds the stack.
abstract class Failure extends Equatable {
  const Failure(this.message);

  /// Human-readable, already-localized-enough-to-show message.
  final String message;

  @override
  List<Object?> get props => [message];
}

/// The camera could not be opened, configured, or streamed.
class CameraFailure extends Failure {
  const CameraFailure([super.message = 'Camera is unavailable.']);
}

/// Edge / contour detection found no usable quadrilateral.
class EdgeDetectionFailure extends Failure {
  const EdgeDetectionFailure([super.message = 'No document edges detected.']);
}

/// Perspective warp / homography computation failed (degenerate corners, etc.).
class ProcessingFailure extends Failure {
  const ProcessingFailure([super.message = 'Image processing failed.']);
}

/// Reading/writing files, building the PDF, or talking to the metadata store.
class StorageFailure extends Failure {
  const StorageFailure([super.message = 'Could not read or write storage.']);
}

/// A required OS permission (camera, photos) was denied.
class PermissionFailure extends Failure {
  const PermissionFailure([super.message = 'Required permission was denied.']);
}
