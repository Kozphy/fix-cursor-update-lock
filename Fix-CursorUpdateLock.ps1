#!/usr/bin/env pwsh
# =============================================================================
# Fix-CursorUpdateLock.ps1
#
# Fixes Cursor Windows auto-update "Access is denied (os error 5)" errors
# caused by stuck inno_updater processes holding file locks on Cursor's
# resources directory.
#
# What it does:
#   1. Kills any running inno_updater processes (they lock resources/)
#   2. Removes stale update state files left by failed updates
#   3. Reports what was found and cleaned
#
# Usage:
#   ./Fix-CursorUpdateLock.ps1
#   pwsh -ExecutionPolicy Bypass -File Fix-CursorUpdateLock.ps1
#
# GitHub: https://github.com/your-username/fix-cursor-update-lock
# =============================================================================

[CmdletBinding()]
param(
    [switch]$Quiet,
    [switch]$WhatIf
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

function Write-Status {
    param([string]$Message)
    if (-not $Quiet) {
        Write-Host $Message
    }
}

function Write-Error-Status {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Red
}

function Write-Success-Status {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Green
}

function Write-Warning-Status {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Yellow
}

$foundAnything = $false
$cleaned = @()

# =============================================================================
# Step 1: Kill stuck inno_updater processes
# =============================================================================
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

# =============================================================================
# Step 2: Remove stale update state files from Cursor install dirs
# =============================================================================
Write-Status "`n=== Step 2: Checking Cursor install directories for stale state ==="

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

# =============================================================================
# Step 3: Remove stale pending events from Cursor roaming data
# =============================================================================
Write-Status "`n=== Step 3: Checking Cursor roaming data for stale events ==="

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

# =============================================================================
# Summary
# =============================================================================
Write-Status "`n=== Summary ==="
if ($foundAnything) {
    Write-Success-Status "Cleanup complete. $($cleaned.Count) item(s) cleaned:"
    foreach ($item in $cleaned) {
        Write-Status "  - $item"
    }
    Write-Status "`nYou can now relaunch Cursor and updates should work normally."
    exit 0
} else {
    Write-Success-Status "No stuck processes or stale state found. All clear."
    exit 0
}