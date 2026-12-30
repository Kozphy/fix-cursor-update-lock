# Changelog

All notable changes to Fix-CursorUpdateLock are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [Unreleased]

### Added
- File logging support (`-LogFile` / `--log-file`) — all actions are written to `%TEMP%\cursor-update-lock-fix.log` by default

### Changed
- Both PowerShell and Python scripts now write structured log entries with timestamps and log levels

## [1.0.0] - 2026-12-30

### Added
- PowerShell script (`Fix-CursorUpdateLock.ps1`) — kills stuck `inno_updater` processes and cleans stale Cursor update state
- Python script (`Fix-CursorUpdateLock.py`) — same functionality, no external dependencies
- `-KillCursorHelpers` / `--kill-cursor-helpers` flag — kills `node.exe` and `rg.exe` processes running from Cursor's install directory
- `-KillAllCursor` / `--kill-all-cursor` flag — also kills `Cursor.exe` itself
- `-WhatIf` / `--what-if` flag — preview changes without making them
- `-Quiet` / `--quiet` flag — silent output for scheduled tasks
- `-LogFile` / `--log-file` parameter — custom log file path
- `Install-ScheduledTask.ps1` — one-command Windows Task Scheduler setup
- GitHub Actions CI testing on Windows
- Issue templates (bug report, feature request)
- MIT License

### Changed
- None

### Removed
- None

### Fixed
- None

[Unreleased]: https://github.com/Kozphy/fix-cursor-update-lock/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/Kozphy/fix-cursor-update-lock/releases/tag/v1.0.0