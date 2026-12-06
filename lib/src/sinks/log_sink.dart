/// A destination for rendered log lines.
abstract class LogSink {
  /// Writes one complete JSON [line] (no trailing newline) for a record
  /// created at [time].
  ///
  /// Implementations must never throw: logging must not take the app down.
  void write(String line, DateTime time);

  /// Releases any resources. Writing after close is ignored.
  Future<void> close();
}
