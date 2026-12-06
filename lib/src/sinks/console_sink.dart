import 'package:flutter/foundation.dart';

import 'log_sink.dart';

/// Prints every line to the terminal / device log.
class ConsoleSink implements LogSink {
  /// Creates a sink that prints through [printer] (`debugPrint` by default).
  ConsoleSink({void Function(String line)? printer})
    : _printer = printer ?? _debugPrint;

  final void Function(String line) _printer;

  static void _debugPrint(String line) => debugPrint(line);

  @override
  void write(String line, DateTime time) {
    try {
      _printer(line);
    } catch (_) {
      // A broken terminal must never break the app.
    }
  }

  @override
  Future<void> close() async {}
}
