#!/usr/bin/env bash
# Runs the OBS GPU watchdog decision tests (scripts/test-obs-gpu-watchdog.ps1)
# under the Windows host's PowerShell. Watch-ObsGpuStall.ps1 runs only on the
# Windows host, so other machines skip.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "skip - not WSL; Watch-ObsGpuStall.ps1 runs on the Windows host"
  exit 0
fi

# WSL may not append the Windows PATH; fall back to the system location.
powershell=$(command -v powershell.exe || true)
: "${powershell:=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe}"

# powershell.exe drains stdin unless it is redirected.
"$powershell" -NoProfile -ExecutionPolicy Bypass \
  -File "$(wslpath -w "$repo_root/scripts/test-obs-gpu-watchdog.ps1")" </dev/null
