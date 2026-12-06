# dart-applog

Structured JSON Lines logging for Flutter apps, built on
[`package:logging`](https://pub.dev/packages/logging). Call `AppLog.init()`
once at startup; from then on **every** `Logger(...)` call in the app is
written as one JSON record to **both the terminal and a daily file** that a
log forwarder can scrape.

It is the Dart sibling of [python-applog](https://github.com/rhody-technologies/python-applog)
and [golang-applog](https://github.com/kevindowdy/golang-applog) and emits the
same record shape, so one pipeline ships logs from every layer of a product.

## Why

- **`package:logging` stays the API.** `AppLog` subscribes to
  `Logger.root.onRecord`; call sites (and third-party packages that use
  `package:logging`) need no changes.
- **Nothing is missed.** One record, one `log_id`; the terminal and file
  copies are the same bytes.
- **Safe.** Sensitive keys (`password`, `token`, `api_key`, `authorization`,
  `cookie`, …) are redacted; a sink failure never throws into app code; an
  unusable log directory degrades to console-only logging.
- **Platform aware.** File logging works on Android, iOS, macOS, Windows and
  Linux; on web (no file system) the console sink plus an optional in-memory
  sink are used, through conditional imports (`dart:io` is never imported on
  web).

## Install

```yaml
dependencies:
  applog:
    git:
      url: https://github.com/kevindowdy/dart-applog.git
      ref: main # pin a tag once releases exist
```

Dependencies: `logging` (dart-lang) and `path_provider` (flutter.dev, all
platforms; used only to find the default log directory).

## Quick start

```dart
import 'package:applog/applog.dart';
import 'package:logging/logging.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLog.init('my-app'); // once, before runApp
  runApp(const MyApp());
}

final _log = Logger('orders');

void createOrder(String id) {
  _log.info('creating order');                                   // plain
  _log.info(LogMessage('order created', {'order_id': id}));      // structured
  _log.event(Level.WARNING, 'slow', fields: {'ms': 1200});       // helper
  _log.severe('save failed', error, stackTrace);                 // exception
}
```

### Structured fields

`package:logging` keeps the original message object on `LogRecord.object`, so
a `LogMessage` (message plus a field map) rides through the normal methods.
Plain strings keep working exactly as before. Fields appear under `extra`.

### Ambient context

```dart
// Every record created inside — across awaits, timers and microtasks —
// carries request_id, without passing it through each layer.
await runWithLogContext({'request_id': id}, () async { ... });

// Give a sub-task its own run_id.
runWithRunId(() => processItem(item));
```

It is built on `Zone` values, the mechanism `LogRecord.zone` exists for.

### Uncaught errors

By default `AppLog.init` also logs `FlutterError.onError` and
`PlatformDispatcher.onError` events at SEVERE **and then calls the handlers
that were installed before**, so the red screen, console dump and test
failures behave as usual. `AppLog.dispose()` restores the previous handlers.

## Log format

```json
{"timestamp":"2026-10-27T14:30:52.294+00:00","log_id":"3f2b9c1e7a4d4f0e9b6a5d8c1e2f7a90","level":"INFO","app":"readlane","run_id":"9881fbb8efee432f8d4454dd5bb03d39","logger":"backend.http","message":"request completed","pid":4242,"extra":{"request_id":"c0ffee","status":200}}
```

| Field | Notes |
|---|---|
| `timestamp` | ISO-8601, milliseconds, numeric offset (UTC by default). |
| `log_id` | UUID4 hex, unique per event, identical in every sink. |
| `level` | `DEBUG` (FINEST/FINER/FINE/CONFIG), `INFO`, `WARNING`, `ERROR` (SEVERE), `CRITICAL` (SHOUT). |
| `app`, `run_id` | App name; per-launch correlation ID. |
| `logger` | The `Logger` name. |
| `message`, `pid` | Message text; process ID (omitted on web). |
| `extra` | `LogMessage` fields + ambient context + `defaultFields`. |
| `exception` | `{type, message, traceback?}` when an error object is logged; a bare stack trace is emitted as `stack`. |

Dart has no cheap call-site metadata, so `module`, `function` and `line` are
omitted (they are optional in the contract).

## Configuration

Resolved as **library default → `--dart-define=APPLOG_*` → argument to
`AppLog.init`**.

| Setting | Argument | `--dart-define` | Default |
|---|---|---|---|
| App name | `appName` (required) | — | — |
| Level | `level` | `APPLOG_LEVEL` (`DEBUG`…`CRITICAL`, or `FINEST`…`SHOUT`) | `INFO` |
| Terminal echo | `console` | `APPLOG_CONSOLE` | `true` |
| File sink | `file` | `APPLOG_FILE` | `true` (no-op on web) |
| Directory | `directory` | `APPLOG_LOG_DIR` | `<application support dir>/logs` |
| UTC | `utc` | `APPLOG_UTC` | `true` |
| Run ID | `runId` | `APPLOG_RUN_ID` | fresh UUID4 |
| Redaction | `redactKeys` | — | see above |
| Default fields | `defaultFields` | — | none (use for app version, flavor) |
| Extra sinks | `extraSinks` | — | none (e.g. `MemorySink`) |

Files are `<app>_YYYYMMDD.jsonl` (the date follows `utc`), appended one record
per write, rolled by opening the next day's file. Nothing is renamed or
truncated; a deleted file is recreated on the next write.

`AppLog.init` is idempotent. Invalid options throw `ArgumentError`; a file sink
that cannot be created never throws (`AppLog.logFilePath` stays `null`).

### Getting the file off a device

On desktop the directory is a normal path (set `APPLOG_LOG_DIR` to put it
somewhere a forwarder watches). On Android/iOS it is inside the app sandbox:
pull it with `adb run-as <package> cat files/logs/<file>` or the Xcode
container download. Shipping logs from devices is intentionally left to a
custom `LogSink`.

## Development

```sh
flutter pub get
dart format --set-exit-if-changed .
flutter analyze
flutter test
# the formatter and context logic also run in a browser:
flutter test --platform chrome test/formatter_test.dart test/context_test.dart
```

Layout: `lib/applog.dart` (public API), `lib/src/` (implementation, sinks
behind conditional imports), `test/`.

See [CHANGELOG.md](CHANGELOG.md).
