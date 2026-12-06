# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `applog` package: `AppLog.init` wires `package:logging` to structured JSON
  Lines sinks (terminal, daily file, optional in-memory) using the record shape
  shared with python-applog and golang-applog. `LogMessage` / `Logger.event`
  for structured fields, `runWithLogContext` / `runWithRunId` for ambient
  zone-based context, key redaction, `--dart-define` configuration, capture of
  `FlutterError.onError` / `PlatformDispatcher.onError` that preserves the
  previous handlers, and console-only degradation when the log directory is
  unusable. File sink is behind conditional imports so web builds compile.
- Unit and widget-binding tests (36), including a Chrome run of the formatter
  and context tests.

### Changed

- The repository is now a Flutter package (`applog`) instead of the template
  app; the platform runner folders, `lib/main.dart` and `.metadata` were
  removed because a package has no runners.
- CI `Test` workflow now runs format check, analyze and tests.

## [0.1.0] - 2026-09-02

### Added

- Flutter create assets

### Changed

- CLAUDE.md customized for Flutter cross-platform applications

## [0.1.0] - 2026-09-02

### Added

- Initial release of the template repository.
