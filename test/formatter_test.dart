import 'dart:async';
import 'dart:convert';

import 'package:applog/applog.dart';
import 'package:applog/src/log_config.dart';
import 'package:applog/src/log_context.dart' show newLogId;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

/// Builds a formatter with predictable settings.
LogRecordFormatter formatter({
  List<String>? redact,
  Map<String, Object?>? defaults,
  bool utc = true,
}) {
  return LogRecordFormatter(
    AppLogConfig.resolve(
      'test-app',
      runId: 'run-1',
      utc: utc,
      redactKeys: redact,
      defaultFields: defaults,
    ),
  );
}

/// Creates a record as `Logger` would.
LogRecord record(
  Level level,
  Object? message, {
  Object? error,
  StackTrace? stack,
  DateTime? time,
}) {
  final object = message is String ? null : message;
  final r = LogRecord(
    level,
    message.toString(),
    'orders',
    error,
    stack,
    Zone.current,
    object,
  );
  return time == null ? r : _withTime(r, time);
}

LogRecord _withTime(LogRecord r, DateTime time) {
  // LogRecord stamps DateTime.now(); the tests only need its fields, so
  // assert on the timestamp's shape rather than faking the clock.
  return r;
}

Map<String, Object?> decode(String line) =>
    jsonDecode(line) as Map<String, Object?>;

void main() {
  test('record carries the full cross-language contract', () {
    final line = formatter().format(record(Level.INFO, 'order created'));

    // Single line, valid JSON.
    expect(line.contains('\n'), isFalse);
    final json = decode(line);
    for (final key in [
      'timestamp',
      'log_id',
      'level',
      'app',
      'run_id',
      'logger',
      'message',
    ]) {
      expect(json.containsKey(key), isTrue, reason: 'missing $key');
    }
    expect(json['level'], 'INFO');
    expect(json['app'], 'test-app');
    expect(json['run_id'], 'run-1');
    expect(json['logger'], 'orders');
    expect(json['message'], 'order created');
    expect(json['log_id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(
      json['timestamp'],
      matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}\+00:00$')),
    );
    expect(json.containsKey('extra'), isFalse);
    expect(json.containsKey('exception'), isFalse);
  });

  test('field order matches the other languages', () {
    final keys = decode(formatter().format(record(Level.INFO, 'x'))).keys
        .take(7)
        .toList();
    expect(keys, [
      'timestamp',
      'log_id',
      'level',
      'app',
      'run_id',
      'logger',
      'message',
    ]);
  });

  test('levels map onto the shared names', () {
    final expected = {
      Level.FINEST: 'DEBUG',
      Level.FINER: 'DEBUG',
      Level.FINE: 'DEBUG',
      Level.CONFIG: 'DEBUG',
      Level.INFO: 'INFO',
      Level.WARNING: 'WARNING',
      Level.SEVERE: 'ERROR',
      Level.SHOUT: 'CRITICAL',
    };
    expected.forEach(
      (level, name) => expect(contractLevelName(level), name, reason: '$level'),
    );
  });

  test('LogMessage fields land under extra', () {
    final json = decode(
      formatter().format(
        record(
          Level.INFO,
          const LogMessage('uploaded', {
            'size': 10,
            'ok': true,
            'tags': ['a', 'b'],
          }),
        ),
      ),
    );
    expect(json['message'], 'uploaded');
    expect(json['extra'], {
      'size': 10,
      'ok': true,
      'tags': ['a', 'b'],
    });
  });

  test('plain Logger calls still work (the standard API is untouched)', () {
    final records = <LogRecord>[];
    final logger = Logger.detached('plain')..level = Level.ALL;
    logger.onRecord.listen(records.add);
    logger.info('hello');
    logger.info(const LogMessage('structured', {'k': 'v'}));
    logger.event(Level.WARNING, 'via extension', fields: {'n': 1});

    final f = formatter();
    expect(decode(f.format(records[0])).containsKey('extra'), isFalse);
    expect(decode(f.format(records[1]))['extra'], {'k': 'v'});
    final third = decode(f.format(records[2]));
    expect(third['level'], 'WARNING');
    expect(third['extra'], {'n': 1});
  });

  test('error and stack trace become the exception object', () {
    final stack = StackTrace.fromString('#0 main (file.dart:1)');
    final json = decode(
      formatter().format(
        record(
          Level.SEVERE,
          'failed',
          error: const FormatException('bad input'),
          stack: stack,
        ),
      ),
    );
    final exception = json['exception'] as Map<String, Object?>;
    expect(exception['type'], 'FormatException');
    expect(exception['message'], contains('bad input'));
    expect(exception['traceback'], '#0 main (file.dart:1)');
  });

  test('a stack trace without an error is kept as stack', () {
    final json = decode(
      formatter().format(
        record(
          Level.WARNING,
          'where am I',
          stack: StackTrace.fromString('#0 here'),
        ),
      ),
    );
    expect(json['stack'], '#0 here');
    expect(json.containsKey('exception'), isFalse);
  });

  test('sensitive keys are redacted, including nested ones', () {
    final line = formatter().format(
      record(
        Level.INFO,
        const LogMessage('login', {
          'password': 'hunter2',
          'API-Key': 'k-1',
          'authToken': 't-2',
          'headers': {'Authorization': 'Bearer abc', 'accept': 'json'},
          'user': 'kd',
        }),
      ),
    );
    final extra = decode(line)['extra'] as Map<String, Object?>;
    expect(extra['password'], '[REDACTED]');
    expect(extra['API-Key'], '[REDACTED]');
    expect(extra['authToken'], '[REDACTED]');
    expect(extra['headers'], {'Authorization': '[REDACTED]', 'accept': 'json'});
    expect(extra['user'], 'kd');
    for (final secret in ['hunter2', 'k-1', 't-2', 'Bearer abc']) {
      expect(line.contains(secret), isFalse, reason: secret);
    }
  });

  test('redaction keys can be replaced', () {
    final json = decode(
      formatter(redact: ['ssn']).format(
        record(
          Level.INFO,
          const LogMessage('x', {'password': 'visible', 'user_ssn': '123'}),
        ),
      ),
    );
    expect(json['extra'], {'password': 'visible', 'user_ssn': '[REDACTED]'});
  });

  test('awkward values never break a line', () {
    final cyclic = <String, Object?>{};
    cyclic['self'] = cyclic;
    final json = decode(
      formatter().format(
        record(
          Level.INFO,
          LogMessage(
            'values',
            {
              'nan': double.nan,
              'inf': double.infinity,
              'dur': const Duration(milliseconds: 1500),
              'when': DateTime.utc(2026, 1, 2, 3, 4, 5, 6),
              'enum': Level.INFO.name,
              'obj': _Throws(),
              'cyclic': cyclic,
              1: 'int key',
            }.map((k, v) => MapEntry(k.toString(), v)),
          ),
        ),
      ),
    );
    final extra = json['extra'] as Map<String, Object?>;
    expect(extra['nan'], 'NaN');
    expect(extra['inf'], 'Infinity');
    expect(extra['dur'], '0:00:01.500000');
    expect(extra['when'], '2026-01-02T03:04:05.006+00:00');
    expect(extra['obj'], contains('toString() threw'));
    expect(extra['1'], 'int key');
    expect(extra.containsKey('cyclic'), isTrue);
  });

  test('defaultFields are merged into every record and can be overridden', () {
    final f = formatter(defaults: {'app_version': '1.2.3', 'flavor': 'dev'});
    final json = decode(
      f.format(record(Level.INFO, const LogMessage('x', {'flavor': 'prod'}))),
    );
    expect(json['extra'], {'app_version': '1.2.3', 'flavor': 'prod'});
  });

  test('log ids are unique version-4 UUIDs', () {
    final ids = {for (var i = 0; i < 500; i++) newLogId()};
    expect(ids.length, 500);
    expect(ids.first[12], '4');
  });

  test('local timestamps carry the local offset', () {
    final json = decode(formatter(utc: false).format(record(Level.INFO, 'x')));
    final offset = DateTime.now().timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    String two(int n) => n.abs().toString().padLeft(2, '0');
    final expected =
        '$sign${two(offset.inHours)}:${two(offset.inMinutes.remainder(60))}';
    expect(
      (json['timestamp'] as String).endsWith(expected),
      isTrue,
      reason: '$json',
    );
  });

  test('config validation fails fast', () {
    expect(() => AppLogConfig.resolve(' '), throwsArgumentError);
    expect(() => AppLogConfig.resolve('a/b'), throwsArgumentError);
    expect(() => AppLogConfig.resolve('..'), throwsArgumentError);
    expect(parseLevel('debug'), Level.FINE);
    expect(parseLevel('Warning'), Level.WARNING);
    expect(parseLevel('critical'), Level.SHOUT);
    expect(() => parseLevel('loud'), throwsArgumentError);
  });
}

/// An object whose toString throws, like a badly written model class.
class _Throws {
  @override
  String toString() => throw StateError('nope');
}
