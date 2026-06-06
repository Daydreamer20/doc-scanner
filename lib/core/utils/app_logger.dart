import 'dart:developer' as developer;

/// Severity levels, mapped to `dart:developer` log levels.
enum LogLevel { debug, info, warning, error }

/// The app's single logging seam. Wraps `dart:developer.log` (visible in the
/// IDE / DevTools, and unlike `print` it is structured and tree-shakeable) so
/// call sites never reach for `print`.
///
/// To ship crash reporting, swap the body of [_emit] for Crashlytics/Sentry —
/// every call site keeps working unchanged.
class AppLogger {
  const AppLogger._();

  static void debug(String message, {String name = 'scanner'}) =>
      _emit(LogLevel.debug, message, name);

  static void info(String message, {String name = 'scanner'}) =>
      _emit(LogLevel.info, message, name);

  static void warning(
    String message, {
    String name = 'scanner',
    Object? error,
  }) =>
      _emit(LogLevel.warning, message, name, error);

  static void error(
    String message, {
    String name = 'scanner',
    Object? error,
    StackTrace? stackTrace,
  }) =>
      _emit(LogLevel.error, message, name, error, stackTrace);

  static void _emit(
    LogLevel level,
    String message,
    String name, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    developer.log(
      message,
      name: '$name/${level.name}',
      level: _severity(level),
      error: error,
      stackTrace: stackTrace,
    );
  }

  static int _severity(LogLevel level) => switch (level) {
        LogLevel.debug => 500,
        LogLevel.info => 800,
        LogLevel.warning => 900,
        LogLevel.error => 1000,
      };
}
