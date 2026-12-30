#!/usr/bin/env pwsh
# =============================================================================
# Fix-CursorUpdateLock.ps1
#
# Fixes Cursor Windows auto-update "Access is denied (os error 5)" errors
# caused by stuck processes holding file locks on Cursor's resources directory.
#
# What it does:
#   1. Kills stuck inno_updater processes (they lock resources/)
#   2. Kills Cursor helper processes (node.exe, rg.exe) that lock resources/
#   3. Removes stale update state files left by failed updates
#   4. Logs all actions to a log file and the console
#
# Usage:
#   ./Fix-CursorUpdateLock.ps1
#   ./Fix-CursorUpdateLock.ps1 -KillCursorHelpers
#   ./Fix-CursorUpdateLock.ps1 -KillCursorHelpers -WhatIf
#   pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -Quiet
#   pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1 -LogFile C:\logs\cursor-fix.log
#
# GitHub: https://github.com/Kozphy/fix-cursor-update-lock
# =============================================================================

[CmdletBinding()]
param(
    [switch]$Quiet,
    [switch]$WhatIf,
    [switch]$KillCursorHelpers,
    [switch]$KillAllCursor,
    [string]$LogFile = "$env:TEMP\cursor-update-lock-fix.log"
)

$ErrorActionPreference = 'Continue'

# Cursor install locations to check
$cursorPaths = @(
    "$env:LOCALAPPDATA\Programs\Cursor",
    "$env:LOCALAPPDATA\Programs\cursor",
    "C:\Program Files\Cursor",
    "C:\Program Files\cursor"
)

$staleFiles = @(
    "cursor-update.journal.json"
)

$staleDirs = @(
    "_bak",
    "_"
)

$roamingStaleFiles = @(
    "cursor-update-pending-events.json"
)

# Process names that can lock Cursor's resources directory when running
# from inside a Cursor install directory
$helperProcessNames = @("node.exe", "rg.exe")

# Log file stream
$logStream = $null

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$timestamp] [$Level] $Message"
    if (-not $Quiet) {
        Write-Host $line
    }
    if ($logStream) {
        try {
            $logStream.WriteLine($line)
            $logStream.Flush()
        } catch {
            # Best effort logging
        }
    }
}

function Write-Status {
    param([string]$Message)
    Write-Log $Message "INFO"
}

function Write-Success-Status {
    param([string]$Message)
    Write-Log $Message "SUCCESS"
}

function Write-Error-Status {
    param([string]$Message)
    Write-Log $Message "ERROR"
}

function Write-Warning-Status {
    param([string]$Message)
    Write-Log $Message "WARNING"
}

# Test whether a process executable path lives under a Cursor install directory
function Test-CursorProcess {
    param([string]$ProcessPath)
    if (-not $ProcessPath) { return $false }
    $lowerPath = $ProcessPath.ToLower()
    foreach ($cursorPath in $cursorPaths) {
        if ($lowerPath -like "$($cursorPath.ToLower())\*") {
            return $true
        }
    }
    return $false
}

$foundAnything = $false
$cleaned = @()

try {
    # Initialize log file
    try {
        $logDir = Split-Path -Parent $LogFile
        if (-not (Test-Path $logDir)) {
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
        }
        $logStream = New-Object System.IO.StreamWriter($LogFile, $true)
        Write-Log "=== Fix-CursorUpdateLock started ===" "INFO"
    } catch {
        Write-Warning-Status "Could not open log file '$LogFile': $($_.Exception.Message)"
    }

    # =========================================================================
    # Step 1: Kill stuck inno_updater processes
    # =========================================================================
    Write-Status "`n=== Step 1: Checking for stuck inno_updater processes ==="

    $innoProcs = Get-Process -Name "inno_updater" -ErrorAction SilentlyContinue

    if ($innoProcs) {
        $foundAnything = $true
        Write-Status "Found $($innoProcs.Count) inno_updater process(es) holding file locks:"

        foreach ($proc in $innoProcs) {
            Write-Status "  - PID $($proc.Id): $($proc.Path)"
            if ($WhatIf) {
                Write-Status "    [WhatIf] Would stop this process"
            } else {
                try {
                    Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                    $cleaned += "Killed inno_updater PID $($proc.Id)"
                    Write-Success-Status "    Stopped"
                } catch {
                    Write-Error-Status "    Failed to stop: $($_.Exception.Message)"
                }
            }
        }
    } else {
        Write-Success-Status "No inno_updater processes found. All clear."
    }

    # =========================================================================
    # Step 2: Kill Cursor helper processes (node.exe, rg.exe) that lock resources/
    # =========================================================================
    Write-Status "`n=== Step 2: Checking for Cursor helper processes locking resources/ ==="

    if (-not $KillCursorHelpers -and -not $KillAllCursor) {
        Write-Status "Skipped. Use -KillCursorHelpers to scan for and kill helper processes."
        Write-Status "  (node.exe, rg.exe running from Cursor's install directory can hold locks)"
    } else {
        $helperProcs = @()
        foreach $name in $helperProcessNames {
            $procs = Get-Process -Name $name -ErrorAction SilentlyContinue
            if ($procs) {
                $helperProcs += $procs
            }
        }

        # If -KillAllCursor, also include Cursor.exe itself
        if ($KillAllCursor) {
            $cursorProcs = Get-Process -Name "Cursor" -ErrorAction SilentlyContinue
            if ($cursorProcs) {
                $helperProcs += $cursorProcs
            }
        }

        # Filter to only processes running from a Cursor install directory
        $cursorHelperProcs = @()
        foreach ($proc in $helperProcs) {
            try {
                $procPath = $proc.Path
                if ($procPath -and (Test-CursorProcess $procPath)) {
                    $cursorHelperProcs += $proc
                }
            } catch {
                # .Path may throw for some processes; skip them
            }
        }

        if ($cursorHelperProcs) {
            $foundAnything = $true
            Write-Status "Found $($cursorHelperProcs.Count) Cursor helper process(es) locking resources/:"

            foreach ($proc in $cursorHelperProcs) {
                $label = if ($proc.ProcessName -eq "Cursor") { "Cursor.exe" } else { $proc.ProcessName }
                Write-Status "  - PID $($proc.Id): $label ($($proc.Path))"
                if ($WhatIf) {
                    Write-Status "    [WhatIf] Would stop this process"
                } else {
                    try {
                        Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                        $cleaned += "Killed $label PID $($proc.Id)"
                        Write-Success-Status "    Stopped"
                    } catch {
                        Write-Error-Status "    Failed to stop: $($_.Exception.Message)"
                    }
                }
            }
        } else {
            Write-Success-Status "No Cursor helper processes found holding locks. All clear."
        }
    }

    # =========================================================================
    # Step 3: Remove stale update state files from Cursor install dirs
    # =========================================================================
    Write-Status "`n=== Step 3: Checking Cursor install directories for stale state ==="

    foreach ($cursorDir in $cursorPaths) {
        if (-not (Test-Path $cursorDir)) {
            continue
        }

        Write-Status "`nChecking: $cursorDir"

        # Stale files in install root
        foreach ($file in $staleFiles) {
            $filePath = Join-Path $cursorDir $file
            if (Test-Path $filePath) {
                $foundAnything = $true
                if ($WhatIf) {
                    Write-Status "  [WhatIf] Would remove: $filePath"
                } else {
                    try {
                        Remove-Item $filePath -Force -ErrorAction Stop
                        $cleaned += "Removed: $filePath"
                        Write-Success-Status "  Removed: $file"
                    } catch {
                        Write-Error-Status "  Failed to remove $file: $($_.Exception.Message)"
                    }
                }
            }
        }

        # Stale directories in install root
        foreach ($dir in $staleDirs) {
            $dirPath = Join-Path $cursorDir $dir
            if (Test-Path $dirPath) {
                $foundAnything = $true
                if ($WhatIf) {
                    Write-Status "  [WhatIf] Would remove directory: $dirPath"
                } else {
                    try {
                        Remove-Item $dirPath -Recurse -Force -ErrorAction Stop
                        $cleaned += "Removed directory: $dirPath"
                        Write-Success-Status "  Removed directory: $dir"
                    } catch {
                        Write-Error-Status "  Failed to remove directory $dir: $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    # =========================================================================
    # Step 4: Remove stale pending events from Cursor roaming data
    # =========================================================================
    Write-Status "`n=== Step 4: Checking Cursor roaming data for stale events ==="

    $roamingCursorDir = "$env:APPDATA\Cursor"
    if (Test-Path $roamingCursorDir) {
        foreach ($file in $roamingStaleFiles) {
            $filePath = Join-Path $roamingCursorDir $file
            if (Test-Path $filePath) {
                $foundAnything = $true
                if ($WhatIf) {
                    Write-Status "  [WhatIf] Would remove: $filePath"
                } else {
                    try {
                        Remove-Item $filePath -Force -ErrorAction Stop
                        $cleaned += "Removed: $filePath"
                        Write-Success-Status "  Removed: $file"
                    } catch {
                        Write-Error-Status "  Failed to remove $file: $($_.Exception.Message)"
                    }
                }
            }
        }
    } else {
        Write-Status "Cursor roaming directory not found (normal if Cursor never ran)."
    }

    # =========================================================================
    # Summary
    # =========================================================================
    Write-Status "`n=== Summary ==="
    if ($foundAnything) {
        Write-Success-Status "Cleanup complete. $($cleaned.Count) item(s) cleaned:"
        foreach ($item in $cleaned) {
            Write-Status "  - $item"
        }
        Write-Status "`nYou can now relaunch Cursor and updates should work normally."
    } else {
        Write-Success-Status "No stuck processes or stale state found. All clear."
    }

    Write-Log "=== Fix-CursorUpdateLock completed ===" "INFO"
}
finally {
    if ($logStream) {
        try {
            $logStream.Close()
            $logStream.Dispose()
        } catch {
            # Best effort cleanup
        }
    }
}
