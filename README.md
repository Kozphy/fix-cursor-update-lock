# Fix Cursor Update Lock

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

### Run manually

```powershell
# Download or clone this repo, then:
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1
```

Or right-click `Fix-CursorUpdateLock.ps1` → **Run with PowerShell**.

### Dry run (see what would be cleaned, without changing anything)

```powershell
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -WhatIf
```

### Kill Cursor helper processes (node.exe, rg.exe)

Cursor's bundled `node.exe` and `rg.exe` can also hold locks on `resources/`, blocking updates. Use `-KillCursorHelpers` to find and kill them:

```powershell
# Scan for Cursor helper processes holding locks
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -KillCursorHelpers

# Dry run: see what would be killed without stopping anything
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -KillCursorHelpers -WhatIf
```

### Kill everything Cursor-related (most aggressive)

Use `-KillAllCursor` to also kill `Cursor.exe` itself. Useful when you need a completely clean slate before updating:

```powershell
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -KillCursorHelpers -KillAllCursor
```

### Silent mode (no output, useful for scheduled tasks)

```powershell
pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -Quiet
```

## Automate with Windows Task Scheduler

Run hourly so stuck updater processes are cleaned before they break your next update:

```powershell
# Run once as Administrator to register the task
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