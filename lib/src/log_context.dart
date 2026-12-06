import 'dart:math';
import 'dart:async';

/// The zone key under which ambient log fields are stored.
const Symbol logContextZoneKey = #applogContext;

/// Reserved field name that overrides the record's top-level `run_id`.
const String runIdField = 'run_id';

/// Runs [body] so that every log record created inside it (including inside
/// futures and timers it starts) carries [fields] under `extra`.
///
/// Nested calls merge, inner values winning. Use it to tag everything done on
/// behalf of one request, screen or user action without passing the values
/// through every layer. A field named `run_id` replaces the record's
/// top-level `run_id` instead.
R runWithLogContext<R>(Map<String, Object?> fields, R Function() body) {
  // Merge with any context from an enclosing call.
  final merged = <String, Object?>{...currentLogContext(), ...fields};
  // Zone values are inherited by everything started inside the zone.
  return runZoned(
    body,
    zoneValues: <Symbol, Object?>{logContextZoneKey: merged},
  );
}

/// Runs [body] under its own correlation [runId] (a fresh one if omitted).
R runWithRunId<R>(R Function() body, {String? runId}) {
  return runWithLogContext(<String, Object?>{
    runIdField: runId ?? newLogId(),
  }, body);
}

/// Returns the ambient fields of the current zone (empty when none).
Map<String, Object?> currentLogContext([Zone? zone]) {
  final value = (zone ?? Zone.current)[logContextZoneKey];
  return value is Map<String, Object?> ? value : const <String, Object?>{};
}

/// Generates a random 32-character hex ID shaped like a UUID4 without dashes.
String newLogId([Random? random]) => _uuid4Hex(random ?? _secure);

final Random _secure = _safeSecure();

/// Uses a secure RNG when the platform has one; falls back to a seeded one.
Random _safeSecure() {
  try {
    return Random.secure();
  } on UnsupportedError {
    return Random(DateTime.now().microsecondsSinceEpoch);
  }
}

String _uuid4Hex(Random random) {
  // Sixteen random bytes carry the 122 random bits of a UUID4.
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  // Stamp the version (4) and variant (10xx) bits.
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
