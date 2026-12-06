import 'dart:collection';

import 'log_sink.dart';

/// Keeps the most recent lines in memory.
///
/// Useful on web (where there is no file), for an in-app diagnostics screen,
/// and for attaching recent logs to a bug report.
class MemorySink implements LogSink {
  /// Creates a sink that keeps at most [capacity] lines.
  MemorySink({this.capacity = 500}) : assert(capacity > 0);

  /// Maximum number of retained lines; the oldest are dropped first.
  final int capacity;

  final Queue<String> _lines = Queue<String>();

  /// The retained lines, oldest first.
  List<String> get lines => List<String>.unmodifiable(_lines);

  @override
  void write(String line, DateTime time) {
    _lines.addLast(line);
    while (_lines.length > capacity) {
      _lines.removeFirst();
    }
  }

  @override
  Future<void> close() async => _lines.clear();
}
