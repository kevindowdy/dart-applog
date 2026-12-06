import 'dart:convert';
import 'dart:io';

import 'package:applog/applog.dart';
import 'package:applog/src/sinks/file_sink_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('applog_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('MemorySink keeps the newest lines up to capacity', () async {
    final sink = MemorySink(capacity: 3);
    for (var i = 0; i < 5; i++) {
      sink.write('line $i', DateTime.now());
    }
    expect(sink.lines, ['line 2', 'line 3', 'line 4']);
    await sink.close();
    expect(sink.lines, isEmpty);
  });

  test('ConsoleSink forwards lines and swallows printer failures', () {
    final seen = <String>[];
    ConsoleSink(printer: seen.add).write('hello', DateTime.now());
    expect(seen, ['hello']);
    ConsoleSink(printer: (_) => throw StateError('closed'))
        .write('x', DateTime.now());
  });

  test(
    'DailyFileSink appends one line per record to <app>_YYYYMMDD.jsonl',
    () async {
      final sink = DailyFileSink(
        directory: dir.path,
        appName: 'app',
        utc: true,
      );
      sink.write('{"a":1}', DateTime.utc(2026, 3, 9, 12));
      sink.write('{"a":2}', DateTime.utc(2026, 3, 9, 13));
      await sink.close();

      final file = File('${dir.path}/app_20260309.jsonl');
      expect(file.readAsLinesSync(), ['{"a":1}', '{"a":2}']);
      expect(file.readAsStringSync().endsWith('\n'), isTrue);
    },
  );

  test('files roll by the record date, not the wall clock', () async {
    final sink = DailyFileSink(directory: dir.path, appName: 'app', utc: true);
    sink.write('late', DateTime.utc(2026, 3, 9, 23, 59, 59));
    sink.write('early', DateTime.utc(2026, 3, 10, 0, 0, 1));
    sink.write('straggler', DateTime.utc(2026, 3, 9, 23, 59, 59, 900));
    await sink.close();

    expect(File('${dir.path}/app_20260309.jsonl').readAsLinesSync(), [
      'late',
      'straggler',
    ]);
    expect(File('${dir.path}/app_20260310.jsonl').readAsLinesSync(), ['early']);
  });

  test('a deleted file is recreated on the next write', () async {
    final sink = DailyFileSink(directory: dir.path, appName: 'app', utc: true);
    final t = DateTime.utc(2026, 3, 9, 12);
    sink.write('before', t);
    File(sink.path).deleteSync();
    sink.write('after', t);
    await sink.close();

    expect(File('${dir.path}/app_20260309.jsonl').readAsLinesSync(), ['after']);
  });

  test(
    'missing directories are created and writes after close are ignored',
    () async {
      final nested = '${dir.path}/a/b/logs';
      final sink = DailyFileSink(directory: nested, appName: 'app', utc: true);
      expect(sink.probe(), isTrue);
      await sink.close();
      final path = sink.path;
      sink.write('ignored', DateTime.now().toUtc());
      expect(File(path).readAsStringSync(), isEmpty);
    },
  );

  test(
    'createFileSink returns null instead of throwing for an unusable directory',
    () async {
      final blocker = File('${dir.path}/blocker')..writeAsStringSync('x');
      final sink = await createFileSink(
        appName: 'app',
        utc: true,
        directory: '${blocker.path}/logs',
      );
      expect(sink, isNull);
    },
  );

  test('many concurrent lines stay valid JSON', () async {
    final sink = DailyFileSink(directory: dir.path, appName: 'app', utc: true);
    final t = DateTime.utc(2026, 3, 9);
    await Future.wait([
      for (var i = 0; i < 200; i++)
        Future(() => sink.write(jsonEncode({'i': i, 'pad': 'x' * 100}), t)),
    ]);
    await sink.close();
    final lines = File(sink.path).readAsLinesSync();
    expect(lines.length, 200);
    expect(lines.map((l) => (jsonDecode(l) as Map)['i']).toSet().length, 200);
  });
}
