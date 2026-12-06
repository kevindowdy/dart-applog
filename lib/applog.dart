/// Structured JSON Lines logging for Flutter apps, built on `package:logging`.
///
/// Call [AppLog.init] once at startup. Every `Logger('x').info(...)` call in
/// the app is then rendered as one JSON record, printed to the terminal and
/// saved to a daily file that a log forwarder can scrape. The record shape is
/// shared with python-applog and golang-applog.
library;

export 'src/app_log.dart' show AppLog;
export 'src/log_config.dart' show AppLogConfig;
export 'src/log_context.dart' show runWithLogContext, runWithRunId;
export 'src/log_message.dart' show LogMessage, StructuredLogging;
export 'src/log_record_formatter.dart'
    show LogRecordFormatter, contractLevelName;
export 'src/sinks/console_sink.dart' show ConsoleSink;
export 'src/sinks/log_sink.dart' show LogSink;
export 'src/sinks/memory_sink.dart' show MemorySink;
