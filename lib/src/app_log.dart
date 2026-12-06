import 'dart:async';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import 'log_config.dart';
import 'log_context.dart';
import 'log_message.dart';
import 'log_record_formatter.dart';
import 'sinks/console_sink.dart';
import 'sinks/file_sink.dart';
import 'sinks/log_sink.dart';

/// Entry point of the module: wires `package:logging` to the sinks.
///
/// `AppLog` does not replace `package:logging`. It subscribes to
/// `Logger.root.onRecord`, so every logger in the app (and in any package
/// that uses `package:logging`) is captured with no change to call sites.
class AppLog {
  AppLog._();

  static StreamSubscription<LogRecord>? _subscription;
  static AppLogConfig? _config;
  static LogRecordFormatter? _formatter;
  static final List<LogSink> _sinks = <LogSink>[];
  static Level? _previousLevel;
  static FlutterExceptionHandler? _previousFlutterOnError;
  static ErrorCallback? _previousPlatformOnError;
  static bool _hooksInstalled = false;
  static String? _filePath;

  /// The active configuration, or `null` before [init].
  static AppLogConfig? get config => _config;

  /// Whether [init] has run (and [dispose] has not).
  static bool get isInitialized => _config != null;

  /// The directory-qualified file receiving records, or `null`.
  static String? get logFilePath => _filePath;

  /// Installs structured logging. Safe to call more than once.
  ///
  /// A second call returns the active configuration without adding sinks, so
  /// repeated initialisation never duplicates log lines. Pass [force] to tear
  /// down and rebuild (tests).
  ///
  /// - [appName] names the app in every record and in file names.
  /// - [level], [console], [file], [utc], [runId], [directory]: see
  ///   [AppLogConfig]; each also has an `APPLOG_*` `--dart-define`.
  /// - [extraSinks] receive every line too (for example a `MemorySink`).
  /// - [captureFlutterErrors] logs `FlutterError.onError` and
  ///   `PlatformDispatcher.onError` events at SEVERE, then hands them to the
  ///   handlers that were installed before, so default behaviour is kept.
  /// - [printer] replaces `debugPrint` for the console sink (tests).
  ///
  /// Throws [ArgumentError] for an invalid name or option value. A file sink
  /// that cannot be created never throws: the console keeps working and
  /// [logFilePath] stays `null`.
  static Future<AppLogConfig> init(
    String appName, {
    Level? level,
    bool? console,
    bool? file,
    bool? utc,
    String? runId,
    String? directory,
    List<String>? redactKeys,
    Map<String, Object?>? defaultFields,
    List<LogSink> extraSinks = const <LogSink>[],
    bool captureFlutterErrors = true,
    void Function(String line)? printer,
    DateTime Function()? clock,
    bool force = false,
  }) async {
    final existing = _config;
    if (existing != null && !force) return existing;
    if (existing != null) await dispose();

    final config = AppLogConfig.resolve(
      appName,
      level: level,
      console: console,
      file: file,
      utc: utc,
      runId: runId,
      directory: directory,
      redactKeys: redactKeys,
      defaultFields: defaultFields,
    );
    // Claim the state before any await so concurrent init calls see it.
    _config = config;
    _formatter = LogRecordFormatter(config);

    if (config.console) _sinks.add(ConsoleSink(printer: printer));
    if (config.file) {
      final fileSink = await createFileSink(
        appName: config.appName,
        utc: config.utc,
        directory: config.directory,
        clock: clock,
      );
      if (fileSink != null) {
        _sinks.add(fileSink);
        _filePath = _pathOf(fileSink);
      }
    }
    _sinks.addAll(extraSinks);

    // The root level gates every logger; hierarchical levels stay opt-in.
    _previousLevel = Logger.root.level;
    Logger.root.level = config.level;
    _subscription = Logger.root.onRecord.listen(_onRecord);

    if (captureFlutterErrors) _installErrorHooks();
    Logger('applog').info(
      LogMessage('logging initialised', <String, Object?>{
        'log_file': _filePath,
        'console': config.console,
        'level': contractLevelName(config.level),
      }),
    );
    if (config.file && _filePath == null && !kIsWeb) {
      Logger('applog').warning('file logging unavailable; using console only');
    }
    return config;
  }

  /// Stops logging to the sinks and restores the previous Flutter handlers.
  static Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    if (_hooksInstalled) {
      FlutterError.onError = _previousFlutterOnError;
      PlatformDispatcher.instance.onError = _previousPlatformOnError;
      _hooksInstalled = false;
    }
    if (_previousLevel != null) Logger.root.level = _previousLevel!;
    for (final sink in _sinks) {
      await sink.close();
    }
    _sinks.clear();
    _config = null;
    _formatter = null;
    _filePath = null;
  }

  /// Renders one record and hands the same line (and log_id) to every sink.
  static void _onRecord(LogRecord record) {
    final formatter = _formatter;
    if (formatter == null) return;
    try {
      // One ID per event, shared by all sinks, so copies can be correlated.
      final line = formatter.format(record, logId: newLogId());
      for (final sink in _sinks) {
        sink.write(line, record.time);
      }
    } catch (_) {
      // Logging must never take the app down.
    }
  }

  /// Logs uncaught framework and platform errors, keeping default handling.
  static void _installErrorHooks() {
    final log = Logger('flutter.error');
    _previousFlutterOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      log.severe(
        LogMessage(details.exceptionAsString(), <String, Object?>{
          if (details.library != null) 'library': details.library,
          if (details.context != null) 'context': details.context.toString(),
        }),
        details.exception,
        details.stack,
      );
      // Preserve default behaviour (console dump, red screen, test failures).
      (_previousFlutterOnError ?? FlutterError.presentError)(details);
    };
    _previousPlatformOnError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      log.severe('uncaught asynchronous error', error, stack);
      // Returning false lets the engine apply its default handling.
      return _previousPlatformOnError?.call(error, stack) ?? false;
    };
    _hooksInstalled = true;
  }

  /// Extracts the path of the file sink without exposing its class publicly.
  static String? _pathOf(LogSink sink) {
    try {
      return (sink as dynamic).path as String?;
    } catch (_) {
      return null;
    }
  }
}
