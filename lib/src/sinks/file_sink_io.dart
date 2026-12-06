import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'log_sink.dart';

/// Creates the daily file sink, or `null` when the directory is unusable.
///
/// Files are named `<app>_YYYYMMDD.jsonl` (the date follows [utc]) so a
/// forwarder that resolves "today's file by date pattern" finds them. When
/// [directory] is null the app's support directory plus `logs` is used.
Future<LogSink?> createFileSink({
  required String appName,
  required bool utc,
  String? directory,
  DateTime Function()? clock,
}) async {
  try {
    final dir =
        directory ?? '${(await getApplicationSupportDirectory()).path}/logs';
    final sink = DailyFileSink(
      directory: dir,
      appName: appName,
      utc: utc,
      clock: clock,
    );
    // Open once now so a bad directory is detected at startup.
    return sink.probe() ? sink : null;
  } catch (_) {
    return null;
  }
}

/// Appends lines to `<app>_YYYYMMDD.jsonl`, rolling at the date change.
///
/// Nothing is renamed or truncated; a new day simply opens a new file. A
/// deleted or replaced file is reopened on the next write.
class DailyFileSink implements LogSink {
  /// Creates the sink; no file is opened until [probe] or the first write.
  DailyFileSink({
    required this.directory,
    required this.appName,
    required this.utc,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Directory holding the log files.
  final String directory;

  /// Application name used in file names.
  final String appName;

  /// Whether the date in the file name is the UTC date.
  final bool utc;

  final DateTime Function() _clock;
  RandomAccessFile? _file;
  String? _path;
  bool _closed = false;

  /// The file currently (or most recently) written to.
  String get path => _path ?? _pathFor(_clock());

  /// Opens today's file; returns false when that is impossible.
  bool probe() => _ensureOpen(_clock());

  String _pathFor(DateTime time) {
    final t = utc ? time.toUtc() : time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final date =
        '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}';
    return '$directory${Platform.pathSeparator}${appName}_$date.jsonl';
  }

  bool _ensureOpen(DateTime time) {
    final want = _pathFor(time);
    // Reuse the handle while it is the right day and the file still exists.
    if (_file != null && want == _path && File(want).existsSync()) return true;
    try {
      _file?.closeSync();
    } catch (_) {}
    _file = null;
    try {
      Directory(directory).createSync(recursive: true);
      _file = File(want).openSync(mode: FileMode.append);
      _path = want;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void write(String line, DateTime time) {
    if (_closed) return;
    try {
      // Route by the record's own date so file and timestamp always agree.
      if (!_ensureOpen(time)) return;
      // One write per record keeps appends from interleaving across processes.
      _file!.writeStringSync('$line\n', encoding: utf8);
    } catch (_) {
      // Drop the handle so the next write retries from scratch.
      _file = null;
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    try {
      _file?.closeSync();
    } catch (_) {}
    _file = null;
  }
}
