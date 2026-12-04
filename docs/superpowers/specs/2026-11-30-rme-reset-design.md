# RME Babyface reset design

## Context

`rme-reset` (an unmanaged `~/.local/bin` wrapper around
`%USERPROFILE%\bin\Reset-RME.ps1`) fixes the Babyface Pro's crackling by
closing TotalMix FX and the Fireface USB Settings tray app, then running
`Restart-Service AudioEndpointBuilder -Force`.

Findings (2026-11-29/30, Windows 11 26200, RME driver 1.2.76.0, Studio One
4.6.2):

- `midisrv` (Windows MIDI Services) depends on `AudioEndpointBuilder`
  (`sc qc midisrv`), so the reset restarts it. Studio One's open MIDI ports
  die and stay dead: External Devices > Reconnect and re-assigning the ports
  did not bring them back. Only restarting Studio One did.
- Running the reset while Studio One held the RME ASIO driver left ASIO
  playback dead. Studio One's meters moved but TotalMix showed nothing on the
  playback channel, across several Studio One restarts, while WDM playback to
  the same channel worked. A USB replug with Studio One closed fixed it.
- `Audiosrv` also depends on `AudioEndpointBuilder`, but `midisrv` does not
  depend on `Audiosrv`. Restarting `Audiosrv` alone restarts `audiodg` (the
  WDM path) and leaves MIDI and ASIO alone.
- A second launch of `firefaceusb_x64.exe` opens the running instance's
  "Fireface USB Settings" dialog. Its "Fireface Settings" page holds Buffer
  Size as Win32 ComboBox `1536` (2048 to 48 samples; the index is stored as
  `ASIO Latency` in the device's `Device Parameters` key) and a USB error
  counter as Static `1541` ("Errors: 0/0"). The existing script notes that
  changing Buffer Size rebuilds the driver's USB isochronous stream.
- The app applies a Buffer Size pick on `CBN_SELENDOK`; a synthetic
  `CBN_SELCHANGE` changes the display only. About 0.3 s after a pick the
  driver writes the new index to `ASIO Latency`, which is the only sign it
  took the size: a change while Studio One plays is inaudible.
- Hosts load `fireface_asio_amd.dll` (64-bit) or `fireface_asio_x86.dll`
  (32-bit, registered under WOW6432Node). A 64-bit `tasklist /m` cannot see
  modules of 32-bit processes, and the 32-bit `tasklist /m` hung for over
  100 s. Toolhelp (`TH32CS_SNAPMODULE | TH32CS_SNAPMODULE32`) lists both and
  scans every process in about 0.4 s.
- `pnputil /restart-device` on the Babyface while `audiodg`, TotalMix or an
  ASIO host holds it fails with 3010 and parks the devnode until a replug or
  reboot (noted in the existing script, verified on this machine).

## Goals

- One command, `rme-reset`, run from WSL, that never breaks a running Studio
  One: it picks what it does from whether an audio host is running.
- Every crackle remedy that is safe in each state.
- After Studio One is closed, a reset as strong as a USB replug, for both the
  Babyface and the UM-ONE MIDI interface.

## Non-goals

- Reviving Studio One's own MIDI or ASIO connections once they are dead. No
  outside process can; the command says so and points at the closed-state
  reset.
- Diagnosing DPC latency or USB power settings.

## Approaches

1. **One command that detects the state** (chosen). Live mode while an audio
   host runs, full mode otherwise.
2. Live and full as two commands. Rejected: picking the wrong one repeats this
   outage.
3. Keep the old reset and only warn when Studio One runs. Rejected: leaves no
   remedy while Studio One is open.

The user asked for every remedy that might help crackling, so live mode also
toggles Buffer Size through the settings dialog even though UI automation is
more fragile than a service restart.

## Design

An audio host is any process with the RME ASIO DLL loaded, or a running
`Studio One.exe` (it holds MIDI through `midisrv` even on another audio
device).

**Live mode** (an audio host runs):

1. Buffer Size one step toward a larger buffer and back, through the settings
   dialog, waiting for the driver between steps. Print the error counter
   before and after. Close the dialog only if the command opened it.
2. Restart `Audiosrv` (elevated), then wait for the Babyface endpoints.
3. Print that Studio One's MIDI, if dead, needs Studio One closed and
   `rme-reset` run again.

TotalMix, the tray app, `AudioEndpointBuilder` and `midisrv` stay untouched.

**Full mode** (no audio host):

1. Close TotalMix and the tray app; reopen them at the end at normal integrity.
2. Elevated: stop `AudioEndpointBuilder` (takes `Audiosrv`, `audiodg` and
   `midisrv` with it), wait for `audiodg` to exit, then
   `pnputil /restart-device` the Babyface and the UM-ONE. Skip a device whose
   devnode is already waiting for a restart, and stop on 3010; both mean
   "replug the cable". Start `AudioEndpointBuilder`, `Audiosrv` and `midisrv`
   again, then wait for the Babyface endpoints.

Buffer Size is not toggled in full mode: the device restart rebuilds the same
stream.

Exit codes: 0 done, 1 failed, 2 replug needed.

## Placement (builder calls)

- `bin/Reset-RME.ps1`: chezmoi target `~/bin/Reset-RME.ps1`, ignored outside
  Windows like `.glzr`. Keeps the current Windows location.
- `run_onchange_after_39-install-windows-rme-reset.sh.tmpl`: WSL-only; copies
  the script to `%USERPROFILE%\bin`, backing up a hand-maintained copy once.
- `dot_local/bin/executable_rme-reset`: WSL-only wrapper (ignored elsewhere).
  It calls `powershell.exe` from PATH, or from the system path when WSL does
  not append the Windows PATH (true on this machine), and lets PowerShell
  resolve `%USERPROFILE%`.
- README section with usage and what each mode does.
