import 'log_sink.dart';

/// Browsers have no writable file system, so no file sink exists on web.
///
/// Returns `null`; `AppLog.init` then relies on the console (and any extra
/// sinks such as a `MemorySink`).
Future<LogSink?> createFileSink({
  required String appName,
  required bool utc,
  String? directory,
  DateTime Function()? clock,
}) async => null;
