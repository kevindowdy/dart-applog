import 'dart:convert';

import 'package:logging/logging.dart';

import 'log_config.dart';
import 'log_context.dart';
import 'log_message.dart';
import 'process_id.dart';

/// Maps a `package:logging` level to the cross-language contract name.
///
/// FINEST/FINER/FINE/CONFIG are `DEBUG`; INFO is `INFO`; WARNING is
/// `WARNING`; SEVERE is `ERROR`; SHOUT is `CRITICAL`.
String contractLevelName(Level level) {
  if (level >= Level.SHOUT) return 'CRITICAL';
  if (level >= Level.SEVERE) return 'ERROR';
  if (level >= Level.WARNING) return 'WARNING';
  if (level >= Level.INFO) return 'INFO';
  return 'DEBUG';
}

/// Renders [LogRecord]s as single-line JSON objects (JSON Lines).
///
/// The shape matches python-applog and golang-applog: `timestamp`, `log_id`,
/// `level`, `app`, `run_id`, `logger`, `message`, `pid`, plus `extra` and
/// `exception` when present. Dart has no cheap call-site metadata, so
/// `module`, `function` and `line` are omitted.
class LogRecordFormatter {
  /// Creates a formatter for [config].
  LogRecordFormatter(this.config) : _pid = currentProcessId();

  /// The configuration in effect.
  final AppLogConfig config;

  final int? _pid;

  /// Returns [record] as one JSON line (without the trailing newline).
  ///
  /// [logId] lets the caller reuse one ID for every sink so the terminal and
  /// file copies of an event share it.
  String format(LogRecord record, {String? logId}) {
    return jsonEncode(toMap(record, logId: logId));
  }

  /// Returns [record] as the ordered map that [format] serialises.
  Map<String, Object?> toMap(LogRecord record, {String? logId}) {
    final context = currentLogContext(record.zone);
    final extra = <String, Object?>{...config.defaultFields};
    // Ambient zone fields, then the message's own fields (which win).
    context.forEach((key, value) {
      if (key != runIdField) _put(extra, key, value);
    });
    final object = record.object;
    if (object is LogMessage) {
      object.fields.forEach((key, value) => _put(extra, key, value));
    }
    final contextRunId = context[runIdField];

    final map = <String, Object?>{
      'timestamp': _timestamp(record.time),
      'log_id': logId ?? newLogId(),
      'level': contractLevelName(record.level),
      'app': config.appName,
      'run_id': contextRunId is String ? contextRunId : config.runId,
      'logger': record.loggerName,
      'message': record.message,
    };
    if (_pid != null) map['pid'] = _pid;
    if (extra.isNotEmpty) map['extra'] = extra;

    final error = record.error;
    if (error != null) {
      map['exception'] = <String, Object?>{
        'type': error.runtimeType.toString(),
        'message': _safeToString(error),
        if (record.stackTrace != null)
          'traceback': record.stackTrace.toString(),
      };
    } else if (record.stackTrace != null) {
      map['stack'] = record.stackTrace.toString();
    }
    return map;
  }

  /// Formats [time] like Python's `isoformat(timespec='milliseconds')`.
  String _timestamp(DateTime time) {
    final t = config.utc ? time.toUtc() : time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final ms = t.millisecond.toString().padLeft(3, '0');
    final offset = t.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final abs = offset.abs();
    return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}'
        'T${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms'
        '$sign${two(abs.inHours)}:${two(abs.inMinutes.remainder(60))}';
  }

  /// Stores [value] under [key], redacting sensitive keys and making the
  /// value JSON-safe.
  void _put(Map<String, Object?> target, String key, Object? value) {
    target[key] = _isSensitive(key) ? '[REDACTED]' : _jsonSafe(value, 0);
  }

  bool _isSensitive(String key) {
    final normalised = key.toLowerCase().replaceAll('-', '_');
    return config.redactKeys.any(normalised.contains);
  }

  /// Converts [value] to something `jsonEncode` accepts, never throwing.
  Object? _jsonSafe(Object? value, int depth) {
    // JSON cannot carry NaN or infinity. This runs first because on the web
    // an infinite double also satisfies `is int`.
    if (value is num && !value.isFinite) return value.toString();
    if (value == null || value is String || value is bool || value is num) {
      return value;
    }
    if (value is DateTime) return _timestamp(value);
    if (value is Duration) return value.toString();
    if (value is Enum) return value.name;
    // Bound recursion so a cyclic structure cannot hang the logger.
    if (depth >= 6) return _safeToString(value);
    if (value is Map) {
      final out = <String, Object?>{};
      value.forEach((k, v) {
        final key = k.toString();
        out[key] = _isSensitive(key) ? '[REDACTED]' : _jsonSafe(v, depth + 1);
      });
      return out;
    }
    if (value is Iterable) {
      return value.map((v) => _jsonSafe(v, depth + 1)).toList();
    }
    return _safeToString(value);
  }

  /// `toString()` that survives user classes whose implementation throws.
  String _safeToString(Object? value) {
    try {
      return value.toString();
    } catch (_) {
      return '<${value.runtimeType}: toString() threw>';
    }
  }
}
