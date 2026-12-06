import 'package:logging/logging.dart';

/// A log message that carries structured fields.
///
/// `package:logging` accepts any object as a message and keeps the original on
/// `LogRecord.object`, so passing a [LogMessage] to the normal `info`,
/// `warning`, `severe`... methods attaches fields without changing the API:
///
/// ```dart
/// log.info(LogMessage('order created', {'order_id': 'A1'}));
/// ```
///
/// Plain string messages keep working exactly as before.
class LogMessage {
  /// Creates a message with optional structured [fields].
  const LogMessage(this.message, [this.fields = const <String, Object?>{}]);

  /// The human-readable text, used as the record's `message`.
  final String message;

  /// Structured data, emitted under the record's `extra` object.
  final Map<String, Object?> fields;

  /// `package:logging` stores `toString()` as `LogRecord.message`.
  @override
  String toString() => message;
}

/// Convenience methods on [Logger] for structured logging.
extension StructuredLogging on Logger {
  /// Logs [message] with structured [fields] at [level].
  ///
  /// [error] and [stackTrace] become the record's `exception` as usual.
  void event(
    Level level,
    String message, {
    Map<String, Object?> fields = const <String, Object?>{},
    Object? error,
    StackTrace? stackTrace,
  }) {
    // Delegate to the standard logging call so nothing else changes.
    log(level, LogMessage(message, fields), error, stackTrace);
  }
}
