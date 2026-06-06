/// Low-level exceptions thrown by data sources (plugins, OpenCV, file IO).
///
/// These NEVER cross into the domain/presentation layers. The repository
/// implementation is the boundary: it catches these and maps them to the
/// corresponding [Failure] on the left of an `Either`.
library;

class CameraException implements Exception {
  const CameraException([this.message = 'Camera operation failed.']);
  final String message;
  @override
  String toString() => 'CameraException: $message';
}

class EdgeDetectionException implements Exception {
  const EdgeDetectionException([this.message = 'Edge detection failed.']);
  final String message;
  @override
  String toString() => 'EdgeDetectionException: $message';
}

class ProcessingException implements Exception {
  const ProcessingException([this.message = 'Image processing failed.']);
  final String message;
  @override
  String toString() => 'ProcessingException: $message';
}

class StorageException implements Exception {
  const StorageException([this.message = 'Storage operation failed.']);
  final String message;
  @override
  String toString() => 'StorageException: $message';
}
