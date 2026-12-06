import 'package:logging/logging.dart';

import 'log_context.dart';

/// Compile-time overrides, set with `--dart-define=APPLOG_LEVEL=DEBUG` etc.
const String _envLevel = String.fromEnvironment('APPLOG_LEVEL');
const String _envConsole = String.fromEnvironment('APPLOG_CONSOLE');
const String _envFile = String.fromEnvironment('APPLOG_FILE');
const String _envUtc = String.fromEnvironment('APPLOG_UTC');
const String _envDir = String.fromEnvironment('APPLOG_LOG_DIR');
const String _envRunId = String.fromEnvironment('APPLOG_RUN_ID');

/// Default key fragments whose values are replaced with `[REDACTED]`.
const List<String> defaultRedactKeys = <String>[
  'password',
  'passwd',
  'secret',
  'token',
  'api_key',
  'apikey',
  'authorization',
  'cookie',
  'credential',
  'private_key',
  'access_key',
];

/// Resolved logging configuration.
///
/// Values resolve as: library default, then `--dart-define=APPLOG_*`, then the
/// explicit argument given to `AppLog.init`.
class AppLogConfig {
  /// Creates a configuration; prefer [AppLogConfig.resolve].
  const AppLogConfig({
    required this.appName,
    required this.level,
    required this.console,
    required this.file,
    required this.utc,
    required this.runId,
    required this.redactKeys,
    this.directory,
    this.defaultFields = const <String, Object?>{},
  });

  /// Resolves a configuration from defaults, `--dart-define`s and arguments.
  ///
  /// Throws [ArgumentError] for an empty or path-like [appName] or an
  /// unrecognised level / boolean value, so misconfiguration fails fast.
  factory AppLogConfig.resolve(
    String appName, {
    Level? level,
    bool? console,
    bool? file,
    bool? utc,
    String? runId,
    String? directory,
    List<String>? redactKeys,
    Map<String, Object?>? defaultFields,
  }) {
    // The app name becomes part of file names, so keep it harmless.
    final name = appName.trim();
    if (name.isEmpty) {
      throw ArgumentError.value(appName, 'appName', 'must not be empty');
    }
    if (name.contains('/') ||
        name.contains(r'\') ||
        name == '.' ||
        name == '..') {
      throw ArgumentError.value(
        appName,
        'appName',
        'must not contain path separators',
      );
    }
    return AppLogConfig(
      appName: name,
      level: level ?? (_envLevel.isEmpty ? Level.INFO : parseLevel(_envLevel)),
      console: console ?? _bool('APPLOG_CONSOLE', _envConsole, true),
      file: file ?? _bool('APPLOG_FILE', _envFile, true),
      utc: utc ?? _bool('APPLOG_UTC', _envUtc, true),
      runId: runId ?? (_envRunId.isEmpty ? newLogId() : _envRunId),
      directory: directory ?? (_envDir.isEmpty ? null : _envDir),
      redactKeys: List<String>.unmodifiable(
        (redactKeys ?? defaultRedactKeys).map((k) => k.toLowerCase()),
      ),
      defaultFields: defaultFields ?? const <String, Object?>{},
    );
  }

  /// Application name, stamped on every record and used in file names.
  final String appName;

  /// Minimum level that is logged (applied to `Logger.root`).
  final Level level;

  /// Whether records are printed to the terminal.
  final bool console;

  /// Whether records are written to a daily file (not available on web).
  final bool file;

  /// Whether timestamps and file dates use UTC rather than local time.
  final bool utc;

  /// Correlation ID shared by every record of this app launch.
  final String runId;

  /// Directory for log files; `null` means `<application support>/logs`.
  final String? directory;

  /// Lower-cased key fragments whose values are redacted.
  final List<String> redactKeys;

  /// Fields merged into every record's `extra` (app version, flavor...).
  final Map<String, Object?> defaultFields;
}

/// Maps a level name to a `package:logging` [Level].
///
/// Accepts the contract names (DEBUG, INFO, WARNING, ERROR, CRITICAL) as well
/// as the native names (FINEST...SHOUT), case-insensitively.
Level parseLevel(String name) {
  switch (name.trim().toUpperCase()) {
    case 'ALL':
      return Level.ALL;
    case 'FINEST':
      return Level.FINEST;
    case 'FINER':
      return Level.FINER;
    case 'FINE':
    case 'DEBUG':
      return Level.FINE;
    case 'CONFIG':
      return Level.CONFIG;
    case 'INFO':
      return Level.INFO;
    case 'WARN':
    case 'WARNING':
      return Level.WARNING;
    case 'ERROR':
    case 'SEVERE':
      return Level.SEVERE;
    case 'CRITICAL':
    case 'FATAL':
    case 'SHOUT':
      return Level.SHOUT;
    case 'OFF':
      return Level.OFF;
  }
  throw ArgumentError.value(name, 'level', 'unknown log level');
}

bool _bool(String name, String raw, bool fallback) {
  if (raw.trim().isEmpty) return fallback;
  switch (raw.trim().toLowerCase()) {
    case '1':
    case 'true':
    case 'yes':
    case 'on':
      return true;
    case '0':
    case 'false':
    case 'no':
    case 'off':
      return false;
  }
  throw ArgumentError.value(raw, name, 'expected true or false');
}
