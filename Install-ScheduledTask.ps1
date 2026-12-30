#!/usr/bin/env pwsh
# =============================================================================
# Install-ScheduledTask.ps1
#
# Installs or removes a Windows Scheduled Task that runs Fix-CursorUpdateLock
# hourly to prevent "Access is denied (os error 5)" Cursor update failures.
#
# Usage:
#   ./Install-ScheduledTask.ps1                              # Install (PowerShell version)
#   ./Install-ScheduledTask.ps1 -UsePython                   # Install (Python version)
#   ./Install-ScheduledTask.ps1 -Remove                      # Remove the task
#   ./Install-ScheduledTask.ps1 -Remove -UsePython           # Remove Python task
#
# Requires Administrator privileges.
#
# GitHub: https://github.com/Kozphy/fix-cursor-update-lock
# =============================================================================

[CmdletBinding()]
param(
    [switch]$UsePython,
    [switch]$Remove,
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'

$taskName = "FixCursorUpdateLock"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

if ($UsePython) {
    $scriptPath = Join-Path $scriptDir "Fix-CursorUpdateLock.py"
    $exe = "python.exe"
    $args = "-File `"$scriptPath`" -Quiet"
} else {
    $scriptPath = Join-Path $scriptDir "Fix-CursorUpdateLock.ps1"
    $exe = "powershell.exe"
    $args = "-ExecutionPolicy Bypass -File `"$scriptPath`" -Quiet"
}

function Write-Status {
    param([string]$Message)
    if (-not $Quiet) {
        Write-Host $Message
    }
}

function Write-Success-Status {
    param([string]$Message)
    if (-not $Quiet) {
        Write-Host $Message -ForegroundColor Green
    }
}

function Write-Error-Status {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Red
}

# Check if running as Administrator
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Error-Status "ERROR: This script must be run as Administrator."
    Write-Status "Right-click PowerShell and select 'Run as Administrator'."
    exit 1
}

if ($Remove) {
    # =========================================================================
    # Remove the scheduled task
    # =========================================================================
    Write-Status "`n=== Removing scheduled task: $taskName ==="

    $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if (-not $existing) {
        Write-Status "Task '$taskName' does not exist. Nothing to remove."
        exit 0
    }

    try {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
        Write-Success-Status "Task '$taskName' removed successfully."
    } catch {
        Write-Error-Status "Failed to remove task: $($_.Exception.Message)"
        exit 1
    }
} else {
    # =========================================================================
    # Install the scheduled task
    # =========================================================================
    Write-Status "`n=== Installing scheduled task: $taskName ==="
    Write-Status "Script: $scriptPath"
    Write-Status "Executor: $exe $args"

    # Check script exists
    if (-not (Test-Path $scriptPath)) {
        Write-Error-Status "ERROR: Script not found: $scriptPath"
        exit 1
    }

    # Create the action
    $action = New-ScheduledTaskAction -Execute $exe -Argument $args

    # Create the trigger: run once now, then repeat every hour for 365 days
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Hours 1) -RepetitionDuration (New-TimeSpan -Days 365)

    # Run with highest privileges
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERNAME" -LogonType S4U -RunLevel Highest

    # Settings: allow on battery, don't stop if on battery, start if available
    $settings = New-ScheduledTaskSettingsSet `
        -AllowStartIfOnBatteries `
        -DontStopIfGoingOnBatteries `
        -StartWhenAvailable `
        -RunOnlyIfNetworkAvailable:$false

    # Register the task (overwrite if exists)
    try {
        Register-ScheduledTask `
            -TaskName $taskName `
            -Action $action `
            -Trigger $trigger `
            -Principal $principal `
            -Settings $settings `
            -Force `
            -ErrorAction Stop
        Write-Success-Status "Task '$taskName' installed successfully."
        Write-Status "It will run every hour, starting now."
        Write-Status "View it in Task Scheduler: Task Scheduler Library > $taskName"
    } catch {
        Write-Error-Status "Failed to install task: $($_.Exception.Message)"
        exit 1
    }
}
