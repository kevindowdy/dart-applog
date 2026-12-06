import 'dart:convert';
import 'dart:io';

import 'package:applog/applog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

void main() {
  late Directory dir;
  late List<String> terminal;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('applog_init');
    terminal = <String>[];
  });
  tearDown(() async {
    await AppLog.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> init({
    List<LogSink> sinks = const [],
    bool errors = false,
    Level? level,
  }) {
    return AppLog.init(
      'test-app',
      directory: dir.path,
      printer: terminal.add,
      extraSinks: sinks,
      captureFlutterErrors: errors,
      level: level,
      runId: 'run-1',
    );
  }

  List<Map<String, Object?>> fileRecords() {
    final file = File(AppLog.logFilePath!);
    return file
        .readAsLinesSync()
        .map((l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
  }

  test(
    'every Logger call reaches the terminal and the file, byte for byte',
    () async {
      await init();
      final log = Logger('orders');

      log.info('plain');
      log.info(const LogMessage('structured', {'order_id': 'A1'}));
      Logger('billing').severe(
        'failed',
        StateError('card declined'),
        StackTrace.fromString('#0 x'),
      );

      final fileLines = File(AppLog.logFilePath!).readAsLinesSync();
      // The init banner is record 0; the three calls follow.
      expect(fileLines.length, 4);
      expect(
        terminal,
        fileLines,
        reason: 'terminal and file must carry identical lines',
      );
      final records = fileRecords();
      expect(records[1]['logger'], 'orders');
      expect(records[2]['extra'], {'order_id': 'A1'});
      expect((records[3]['exception'] as Map)['type'], 'StateError');
      expect(records.map((r) => r['log_id']).toSet().length, 4);
      expect(AppLog.logFilePath, matches(RegExp(r'test-app_\d{8}\.jsonl$')));
    },
  );

  test('init is idempotent: no duplicate lines', () async {
    await init();
    final again = await AppLog.init(
      'other',
      directory: '/nonexistent',
      printer: terminal.add,
    );
    expect(again.appName, 'test-app');

    Logger('x').info('once');
    expect(terminal.where((l) => l.contains('"once"')).length, 1);
  });

  test('level filtering applies', () async {
    await init(level: Level.WARNING);
    Logger('x').info('hidden');
    Logger('x').warning('shown');
    expect(terminal.any((l) => l.contains('hidden')), isFalse);
    expect(terminal.any((l) => l.contains('shown')), isTrue);
  });

  test('extra sinks receive the same lines', () async {
    final memory = MemorySink();
    await init(sinks: [memory]);
    Logger('x').info('hello');
    expect(memory.lines.last, terminal.last);
  });

  test('console and file can be disabled', () async {
    await AppLog.init(
      'quiet',
      console: false,
      file: false,
      printer: terminal.add,
    );
    Logger('x').info('nothing printed');
    expect(terminal, isEmpty);
    expect(AppLog.logFilePath, isNull);
  });

  test('an unusable directory degrades to console only', () async {
    final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
    await AppLog.init(
      'degraded',
      directory: '${blocker.path}/logs',
      printer: terminal.add,
    );
    Logger('x').info('still logging');
    expect(AppLog.logFilePath, isNull);
    expect(terminal.any((l) => l.contains('still logging')), isTrue);
    expect(terminal.any((l) => l.contains('file logging unavailable')), isTrue);
  });

  test('invalid configuration throws and installs nothing', () async {
    expect(() => AppLog.init('a/b'), throwsArgumentError);
    expect(AppLog.isInitialized, isFalse);
  });

  test('FlutterError and platform errors are logged and still handled by previous handlers', () async {
    final handled = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = handled.add;
    addTearDown(() => FlutterError.onError = previous);
    final previousPlatform = PlatformDispatcher.instance.onError;
    var platformHandled = false;
    PlatformDispatcher.instance.onError = (e, s) => platformHandled = true;
    addTearDown(() => PlatformDispatcher.instance.onError = previousPlatform);

    await init(errors: true);
    FlutterError.onError!(
      FlutterErrorDetails(
        exception: StateError('widget exploded'),
        library: 'widgets',
      ),
    );
    final result = PlatformDispatcher.instance.onError!(
      ArgumentError('async boom'),
      StackTrace.current,
    );

    final records = fileRecords();
    final flutterRecord = records.firstWhere(
      (r) => r['logger'] == 'flutter.error' && r['level'] == 'ERROR',
    );
    expect((flutterRecord['extra'] as Map)['library'], 'widgets');
    expect((flutterRecord['exception'] as Map)['type'], 'StateError');
    expect(
      handled.length,
      1,
      reason: 'the previous FlutterError handler must still run',
    );
    expect(platformHandled, isTrue);
    expect(
      result,
      isTrue,
      reason: 'the previous platform handler decides the result',
    );

    await AppLog.dispose();
    expect(
      PlatformDispatcher.instance.onError!(Object(), StackTrace.current),
      isTrue,
      reason: 'dispose restores the previous platform handler',
    );
  });

  test('dispose stops logging and restores the root level', () async {
    final before = Logger.root.level;
    await init(level: Level.ALL);
    await AppLog.dispose();
    Logger('x').info('after dispose');
    expect(terminal.any((l) => l.contains('after dispose')), isFalse);
    expect(Logger.root.level, before);
    expect(AppLog.isInitialized, isFalse);
  });

  test('forced re-init rebuilds the sinks', () async {
    await init();
    final other = <String>[];
    await AppLog.init(
      'second',
      console: true,
      file: false,
      printer: other.add,
      force: true,
    );
    Logger('x').info('hi');
    expect(other.any((l) => l.contains('"app":"second"')), isTrue);
    expect(terminal.any((l) => l.contains('"hi"')), isFalse);
  });
}
