#!/usr/bin/env python3
"""
Fix-CursorUpdateLock.py

Fixes Cursor Windows auto-update "Access is denied (os error 5)" errors
caused by stuck processes holding file locks on Cursor's resources directory.

What it does:
  1. Kills stuck inno_updater processes (they lock resources/)
  2. Kills Cursor helper processes (node.exe, rg.exe) that lock resources/
  3. Removes stale update state files left by failed updates
  4. Logs all actions to a log file and the console

Usage:
  python Fix-CursorUpdateLock.py
  python Fix-CursorUpdateLock.py --kill-cursor-helpers
  python Fix-CursorUpdateLock.py --kill-cursor-helpers --what-if
  python Fix-CursorUpdateLock.py --quiet
  python Fix-CursorUpdateLock.py --log-file C:\logs\cursor-fix.log

GitHub: https://github.com/Kozphy/fix-cursor-update-lock
"""

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path
from datetime import datetime

CURSOR_PATHS = [
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "Cursor",
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "cursor",
    Path("C:/Program Files/Cursor"),
    Path("C:/Program Files/cursor"),
]

STALE_FILES = ["cursor-update.journal.json"]
STALE_DIRS = ["_bak", "_"]
ROAMING_STALE_FILES = ["cursor-update-pending-events.json"]
HELPER_PROCESS_NAMES = ["node.exe", "rg.exe"]

# Module-level flags set by argparse
quiet = False
what_if = False
kill_cursor_helpers = False
kill_all_cursor = False
log_file_path = None
log_file = None


def status(msg):
    """Print a status message unless quiet mode."""
    if not quiet:
        print(msg)
    log_write(msg, "INFO")


def error(msg):
    """Print an error message to stderr and log."""
    print(msg, file=sys.stderr)
    log_write(msg, "ERROR")


def success(msg):
    """Print a success message."""
    if not quiet:
        print(msg)
    log_write(msg, "SUCCESS")


def warning(msg):
    """Print a warning message."""
    if not quiet:
        print(msg)
    log_write(msg, "WARNING")


def log_write(msg, level):
    """Write a message to the log file."""
    global log_file
    if log_file:
        try:
            timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
            log_file.write(f"[{timestamp}] [{level}] {msg}\n")
            log_file.flush()
        except Exception:
            pass  # Best effort logging


def run_cmd(cmd):
    """Run a command and return stdout lines."""
    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=10
        )
        return result.stdout.strip().splitlines()
    except Exception:
        return []


def get_processes_by_name(name):
    """Return list of (pid, executable_path) tuples for processes matching name."""
    processes = []
    lines = run_cmd(
        ["tasklist", "/FO", "CSV", "/FI", f"IMAGENAME eq {name}"]
    )
    # Skip header line
    for line in lines[1:]:
        if not line.strip():
            continue
        # CSV format: "Image Name","PID","Session Name","Session#","Mem Usage"
        parts = line.split(",")
        if len(parts) >= 2:
            pid_str = parts[1].strip('"')
            try:
                pid = int(pid_str)
            except ValueError:
                continue
            # Get executable path via wmic
            path_lines = run_cmd(
                ["wmic", "process", f"where ProcessId={pid}",
                 "get", "ExecutablePath", "/VALUE"]
            )
            exe_path = ""
            for pl in path_lines:
                if pl.startswith("ExecutablePath="):
                    exe_path = pl.split("=", 1)[1].strip()
                    break
            processes.append((pid, exe_path))
    return processes


def kill_process(pid):
    """Kill a process by PID. Returns True on success."""
    if what_if:
        status(f"  [WhatIf] Would stop PID {pid}")
        return True
    try:
        result = subprocess.run(
            ["taskkill", "/F", "/PID", str(pid)],
            capture_output=True, text=True, timeout=10
        )
        return result.returncode == 0
    except Exception:
        return False


def remove_file(path):
    """Remove a file. Returns True on success."""
    if what_if:
        status(f"  [WhatIf] Would remove: {path}")
        return True
    try:
        os.remove(path)
        return True
    except Exception as e:
        error(f"  Failed to remove {path}: {e}")
        return False


def remove_dir(path):
    """Remove a directory tree. Returns True on success."""
    if what_if:
        status(f"  [WhatIf] Would remove directory: {path}")
        return True
    try:
        shutil.rmtree(path, ignore_errors=True)
        return True
    except Exception as e:
        error(f"  Failed to remove directory {path}: {e}")
        return False


def is_cursor_process(path):
    """Check if a process executable path lives under a Cursor install directory."""
    if not path:
        return False
    lower = path.lower()
    for cp in CURSOR_PATHS:
        if lower.startswith(str(cp).lower()):
            return True
    return False


def main():
    global quiet, what_if, kill_cursor_helpers, kill_all_cursor, log_file_path, log_file

    parser = argparse.ArgumentParser(
        description="Fix Cursor Windows auto-update 'Access is denied' errors"
    )
    parser.add_argument(
        "--quiet", action="store_true",
        help="Silent mode (no output, useful for scheduled tasks)"
    )
    parser.add_argument(
        "--what-if", action="store_true",
        help="Show what would be done without making changes"
    )
    parser.add_argument(
        "--kill-cursor-helpers", action="store_true",
        help="Kill Cursor helper processes (node.exe, rg.exe)"
    )
    parser.add_argument(
        "--kill-all-cursor", action="store_true",
        help="Also kill Cursor.exe itself for a clean slate"
    )
    parser.add_argument(
        "--log-file", type=str,
        default=os.path.join(os.environ.get("TEMP", ""), "cursor-update-lock-fix.log"),
        help="Path to log file (default: %TEMP%\\cursor-update-lock-fix.log)"
    )
    args = parser.parse_args()

    quiet = args.quiet
    what_if = args.what_if
    kill_cursor_helpers = args.kill_cursor_helpers or args.kill_all_cursor
    kill_all_cursor = args.kill_all_cursor
    log_file_path = args.log_file

    # Initialize log file
    try:
        log_dir = os.path.dirname(log_file_path)
        if log_dir and not os.path.exists(log_dir):
            os.makedirs(log_dir, exist_ok=True)
        log_file = open(log_file_path, "a", encoding="utf-8")
        log_write("=== Fix-CursorUpdateLock started ===", "INFO")
    except Exception as e:
        print(f"Warning: Could not open log file '{log_file_path}': {e}", file=sys.stderr)
        log_file = None

    found_anything = False
    cleaned = []

    try:
        # =====================================================================
        # Step 1: Kill stuck inno_updater processes
        # =====================================================================
        status("\n=== Step 1: Checking for stuck inno_updater processes ===")

        inno_procs = get_processes_by_name("inno_updater.exe")

        if inno_procs:
            found_anything = True
            status(f"Found {len(inno_procs)} inno_updater process(es) holding file locks:")
            for pid, path in inno_procs:
                status(f"  - PID {pid}: {path}")
                if kill_process(pid):
                    cleaned.append(f"Killed inno_updater PID {pid}")
                    success("    Stopped")
                else:
                    error(f"    Failed to stop PID {pid}")
        else:
            success("No inno_updater processes found. All clear.")

        # =====================================================================
        # Step 2: Kill Cursor helper processes (node.exe, rg.exe) locking resources/
        # =====================================================================
        status("\n=== Step 2: Checking for Cursor helper processes locking resources/ ===")

        if not kill_cursor_helpers:
            status("Skipped. Use --kill-cursor-helpers to scan for and kill helper processes.")
            status("  (node.exe, rg.exe running from Cursor's install directory can hold locks)")
        else:
            helper_procs = []
            for name in HELPER_PROCESS_NAMES:
                procs = get_processes_by_name(name)
                helper_procs.extend(procs)

            if kill_all_cursor:
                cursor_procs = get_processes_by_name("Cursor.exe")
                helper_procs.extend(cursor_procs)

            cursor_helper_procs = [
                (pid, path) for pid, path in helper_procs if is_cursor_process(path)
            ]

            if cursor_helper_procs:
                found_anything = True
                status(f"Found {len(cursor_helper_procs)} Cursor helper process(es) locking resources/:")
                for pid, path in cursor_helper_procs:
                    if path and path.lower().endswith("cursor.exe"):
                        label = "Cursor.exe"
                    elif path:
                        label = Path(path).name
                    else:
                        label = "unknown"
                    status(f"  - PID {pid}: {label} ({path})")
                    if kill_process(pid):
                        cleaned.append(f"Killed {label} PID {pid}")
                        success("    Stopped")
                    else:
                        error(f"    Failed to stop PID {pid}")
            else:
                success("No Cursor helper processes found holding locks. All clear.")

        # =====================================================================
        # Step 3: Remove stale update state files from Cursor install dirs
        # =====================================================================
        status("\n=== Step 3: Checking Cursor install directories for stale state ===")

        for cursor_dir in CURSOR_PATHS:
            if not cursor_dir.exists():
                continue

            status(f"\nChecking: {cursor_dir}")

            for filename in STALE_FILES:
                file_path = cursor_dir / filename
                if file_path.exists():
                    found_anything = True
                    if remove_file(file_path):
                        cleaned.append(f"Removed: {file_path}")
                        success(f"  Removed: {filename}")

            for dirname in STALE_DIRS:
                dir_path = cursor_dir / dirname
                if dir_path.exists():
                    found_anything = True
                    if remove_dir(dir_path):
                        cleaned.append(f"Removed directory: {dir_path}")
                        success(f"  Removed directory: {dirname}")

        # =====================================================================
        # Step 4: Remove stale pending events from Cursor roaming data
        # =====================================================================
        status("\n=== Step 4: Checking Cursor roaming data for stale events ===")

        roaming_dir = Path(os.environ.get("APPDATA", "")) / "Cursor"
        if roaming_dir.exists():
            for filename in ROAMING_STALE_FILES:
                file_path = roaming_dir / filename
                if file_path.exists():
                    found_anything = True
                    if remove_file(file_path):
                        cleaned.append(f"Removed: {file_path}")
                        success(f"  Removed: {filename}")
        else:
            status("Cursor roaming directory not found (normal if Cursor never ran).")

        # =====================================================================
        # Summary
        # =====================================================================
        status("\n=== Summary ===")
        if found_anything:
            success(f"Cleanup complete. {len(cleaned)} item(s) cleaned:")
            for item in cleaned:
                status(f"  - {item}")
            status("\nYou can now relaunch Cursor and updates should work normally.")
        else:
            success("No stuck processes or stale state found. All clear.")

        log_write("=== Fix-CursorUpdateLock completed ===", "INFO")
    finally:
        if log_file:
            try:
                log_file.close()
            except Exception:
                pass


if __name__ == "__main__":
    main()