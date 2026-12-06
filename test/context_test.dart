import 'dart:async';
import 'dart:convert';

import 'package:applog/applog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

void main() {
  late LogRecordFormatter formatter;
  late Logger logger;
  late List<LogRecord> records;

  setUp(() {
    formatter = LogRecordFormatter(
      AppLogConfig.resolve('t', runId: 'proc-run'),
    );
    logger = Logger.detached('ctx')..level = Level.ALL;
    records = <LogRecord>[];
    logger.onRecord.listen(records.add);
  });

  Map<String, Object?> decode(LogRecord r) =>
      jsonDecode(formatter.format(r)) as Map<String, Object?>;

  test('ambient fields reach every record created inside the zone', () async {
    await runWithLogContext({'request_id': 'r-1'}, () async {
      logger.info('sync');
      await Future<void>.delayed(Duration.zero);
      logger.info('after await');
      scheduleMicrotask(() => logger.info('microtask'));
      await Future<void>.delayed(Duration.zero);
    });
    logger.info('outside');

    expect(records.length, 4);
    for (final r in records.take(3)) {
      expect(decode(r)['extra'], {'request_id': 'r-1'}, reason: r.message);
    }
    expect(decode(records[3]).containsKey('extra'), isFalse);
  });

  test('nested contexts merge and the inner value wins', () {
    runWithLogContext({'a': 1, 'b': 1}, () {
      runWithLogContext({'b': 2, 'c': 3}, () => logger.info('inner'));
      logger.info('outer');
    });
    expect(decode(records[0])['extra'], {'a': 1, 'b': 2, 'c': 3});
    expect(decode(records[1])['extra'], {'a': 1, 'b': 1});
  });

  test('message fields win over ambient fields', () {
    runWithLogContext({
      'k': 'ambient',
    }, () => logger.info(const LogMessage('m', {'k': 'explicit'})));
    expect(decode(records.single)['extra'], {'k': 'explicit'});
  });

  test('runWithRunId overrides the top-level run_id only inside the zone', () {
    runWithRunId(() => logger.info('job'), runId: 'job-7');
    logger.info('plain');
    runWithRunId(() => logger.info('generated'));

    expect(decode(records[0])['run_id'], 'job-7');
    expect(
      decode(records[0]).containsKey('extra'),
      isFalse,
      reason: 'run_id is not extra',
    );
    expect(decode(records[1])['run_id'], 'proc-run');
    expect(decode(records[2])['run_id'], matches(RegExp(r'^[0-9a-f]{32}$')));
  });
}
