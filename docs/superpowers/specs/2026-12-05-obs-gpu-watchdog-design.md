# OBS GPU stall watchdog design

## Context

On 2026-12-04 the Windows host (RTX 2060 SUPER 8 GB, NVIDIA driver
32.0.16.1088, Windows 11 26200) froze three times while VRChat ran in crowded
instances with OBS recording. Each time the screen went black, GlazeWM and
VRChat stopped answering, and the desktop came back only after the OBS process
was gone.

Findings from the event logs, the VRChat, OBS and Oculus logs, performance
counters and a WPR CPU trace:

| Stall | Began | OBS | Recovered |
|---|---|---|---|
| 1 | 04:31 | shut down at 04:39, process hung in exit for about 12 min | 04:51, when the process vanished |
| 2 | 23:04 | shut down at 23:07, crashed at 23:09:53 | 23:09:49 |
| 3 | 23:48 | `taskkill /F` at 23:52:29; the process took about 6 min to exit | 23:58 to 00:00:47 |

- During the stalls: GPU engine utilisation about 0 %, the System process at
  110 to 140 % of a core with its hottest thread at 100 % (a different TID
  across samples in the third stall), and no TDR event. `nvidia-smi` hung for
  over 60 s in the first stall and answered at once in the third.
- Dedicated VRAM in use read 5.8 GB of 8 GB in the first stall and 7.6 to
  7.7 GB in the third, so VRAM alone does not mark the stall.
- VRChat's window answered `Responding=False`, VRChat used 10.7 % (first) and
  12.9 % (third) of a core, and its log stopped writing the `FPS:` line it
  writes every 10 s. The longest gap seen while loading a world was 90 s; the
  stalls lasted 5 to 20 min.
- All evening VRChat ran at 8 to 14 FPS with repeated
  `[TextureManagement] Over cache size` errors; the morning session ran at 25
  to 35 FPS.
- OBS never hooked VRChat (no `game-capture` lines in its logs). The active
  sources were a 2560x1440 display capture and two window captures.
- After recovery, an EasyAntiCheat_EOS.sys kernel thread kept about a third of
  a core busy in the System process, and SearchIndexer.exe about three
  quarters of a core. Neither is shown to cause the stall.
- 2026-12-05 01:00: VRChat hung on its own after leaving an instance, with
  6.7 GB of VRAM in use and 96 to 99 % of a core busy. OBS played no part.

The cause of the stall is not proven; the CPU trace was taken after
recovery. What is consistent: VRChat hung while idling on the GPU, and
recovery once OBS's process is gone.

## Goals

- Kill OBS automatically when that stall happens, so recovery does not wait
  for someone to notice and run `taskkill`.
- Never kill OBS when VRChat hangs for its own reasons: a wrong kill cuts the
  recording and loses the replay buffer.
- No UAC prompt; start at logon.

## Non-goals

- Fixing the stall itself or proving its cause.
- Recovering without killing OBS. Win+Ctrl+Shift+B, the display-driver reset
  hotkey, cannot be sent by a program.

## Approaches

1. **Watchdog that kills OBS** (chosen, by the user).
2. Watchdog that only notifies. Rejected by the user: a notification is not
   visible on a black screen.
3. Keep OBS from running with VRChat. Rejected: the user records VRChat.

## Design

`Watch-ObsGpuStall.ps1` polls every 10 s and kills `obs64.exe` only when all
of these hold:

- VRChat's current log (created no earlier than the VRChat process) has had
  no `FPS:` line for 180 s.
- VRChat's window has not answered for 3 polls in a row.
- VRChat used under 50 % of a core since the previous poll. This is what
  tells a GPU stall (10.7 and 12.9 %) from VRChat hanging on its own (96 to
  99 %).
- No kill in the last 15 min.

An unknown reading (no FPS line yet, no previous poll to measure CPU against)
counts against a kill. Dedicated VRAM is read once the window has hung for 3
polls (the counter query takes about 1.6 s) and logged, not used to decide.
The log records each start, each kill with its readings, a hung VRChat it left
alone, when the killed OBS exited, and when VRChat drew a frame again. `-Once`
prints one poll's readings and the decision without acting.

## Placement

- `bin/Watch-ObsGpuStall.ps1`: chezmoi target `~/bin`, ignored outside
  Windows like `Reset-RME.ps1`.
- `run_onchange_after_41-install-windows-obs-gpu-watchdog.sh.tmpl`: WSL only.
  Copies the script to `%USERPROFILE%\bin`, points a Startup shortcut at it,
  stops a running copy and starts the new one through `Win32_Process.Create`
  so it is not a child of the WSL-launched PowerShell.
- `scripts/test-obs-gpu-watchdog.{sh,ps1}`: the decision tests, run by the
  `obs-gpu-watchdog` pre-commit hook on WSL.
- README section with the conditions and the `-Once` check.
