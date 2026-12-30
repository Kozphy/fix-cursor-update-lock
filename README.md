# Fix Cursor Update Lock

[![CI](https://github.com/Kozphy/fix-cursor-update-lock/actions/workflows/test.yml/badge.svg)](https://github.com/Kozphy/fix-cursor-update-lock/actions/workflows/test.yml)
[![License](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
[![PowerShell](https://img.shields.io/badge/powershell-5.1+-blue.svg)](Fix-CursorUpdateLock.ps1)
[![Python](https://img.shields.io/badge/python-3.x+-blue.svg)](Fix-CursorUpdateLock.py)
[![Windows](https://img.shields.io/badge/windows-10%2F11-blue.svg)](https://github.com/Kozphy/fix-cursor-update-lock)

Fixes Cursor Windows auto-update **"Access is denied (os error 5)"** errors caused by stuck `inno_updater` processes holding file locks on Cursor's `resources` directory.

## The Problem

When Cursor auto-updates on Windows, the Inno Setup updater (`inno_updater.exe`) tries to move the `resources` directory to `_bak` during the backup phase. If a previous update left a stuck `inno_updater` process running, it holds open file handles on `resources/`, and Windows returns:

```
There was an error while moving "resources"
Access is denied (os error 5)
```

The update then rolls back, and Cursor stays on the old version — or worse, appears "uninstalled."

This is a **known Cursor bug** [tracked on the Cursor forum](https://forum.cursor.com/t/windows-inno-updater-access-is-denied-os-error-5-deleting-resources-reproduced-3-times/168867). The Cursor team is aware but has not fully fixed it yet.

## What This Script Does

1. **Kills** any stuck `inno_updater` processes holding locks on `resources/`
2. **Kills** Cursor helper processes (`node.exe`, `rg.exe`) running from Cursor's install directory that can also lock `resources/` (use `-KillCursorHelpers`)
3. **Removes** stale update state left by failed updates:
   - `cursor-update.journal.json`
   - `cursor-update-pending-events.json`
   - `_bak` directory (incomplete backup from failed update)
   - `_` directory (staged update files)
4. **Reports** what was found and cleaned

## Usage

Both PowerShell and Python versions are available. Use whichever you prefer.

### PowerShell version

```powershell
# Run manually
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1

# Dry run (see what would be cleaned, without changing anything)
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -WhatIf

# Kill Cursor helper processes (node.exe, rg.exe)
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -KillCursorHelpers

# Kill everything Cursor-related (most aggressive)
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -KillCursorHelpers -KillAllCursor

# Silent mode (useful for scheduled tasks)
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -Quiet
```

Or right-click `Fix-CursorUpdateLock.ps1` → **Run with PowerShell**.

### Python version

```powershell
# Run manually
python Fix-CursorUpdateLock.py

# Dry run (see what would be cleaned, without changing anything)
python Fix-CursorUpdateLock.py --what-if

# Kill Cursor helper processes (node.exe, rg.exe)
python Fix-CursorUpdateLock.py --kill-cursor-helpers

# Kill everything Cursor-related (most aggressive)
python Fix-CursorUpdateLock.py --kill-cursor-helpers --kill-all-cursor

# Silent mode (useful for scheduled tasks)
python Fix-CursorUpdateLock.py --quiet
```

No external dependencies required — uses only Python standard library.

### Log file

All actions are logged to `%TEMP%\cursor-update-lock-fix.log` by default. Use `-LogFile` / `--log-file` to specify a different path:

```powershell
# PowerShell
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -LogFile C:\logs\cursor-fix.log

# Python
python Fix-CursorUpdateLock.py --log-file C:\logs\cursor-fix.log
```

This is useful for reviewing what was cleaned during scheduled task runs.

## Automate with Windows Task Scheduler

Run hourly so stuck updater processes are cleaned before they break your next update.

### One-command install

Open PowerShell as Administrator and run:

```powershell
# Install using the PowerShell version
./Install-ScheduledTask.ps1

# Or install using the Python version
./Install-ScheduledTask.ps1 -UsePython

# Remove the task
./Install-ScheduledTask.ps1 -Remove
```

### Manual setup (alternative)

```powershell
# PowerShell version
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -File `"C:\path\to\Fix-CursorUpdateLock.ps1`" -Quiet"
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 1) -RepetitionDuration (New-TimeSpan -Days 365)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERNAME" -LogonType S4U -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
Register-ScheduledTask -TaskName "FixCursorUpdateLock" -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force
```

## Prevention Tips

- **Disable Cursor auto-updates**: Settings → search `update.mode` → set to `none`. Update manually by downloading the latest installer from Cursor's website.
- **Remove Cursor's `bin` folder from your Windows PATH**: Cursor adds `resources\app\bin` to PATH, and other apps (VS Code, terminals) watching that folder can hold locks on it.
- **Fully close Cursor before updating**: Make sure no `Cursor.exe`, `node.exe`, or `rg.exe` processes remain in Task Manager.

## Requirements

- Windows 10 or 11
- PowerShell 5.1+ or PowerShell Core 7+

## License

MIT License — free to use, modify, and distribute.

## Contributing

Issues and pull requests welcome. This is a community workaround for a Cursor bug; if Cursor fixes the root cause, this script becomes unnecessary.

---

Made with ❤️ for the Cursor community.