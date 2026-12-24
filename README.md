# dotfiles

Public chezmoi source for Windows, WSL Ubuntu, macOS, and NixOS dotfiles and agent workflows.

## Fresh NixOS

On NixOS the system configuration installs everything this repository only configures: `git`, `curl`, `mise`, `fish` (as the login shell), `tmux`, `gcc`, and on desktops WezTerm, `wl-clipboard` (Neovim's clipboard), `cloudflared` (for `cloudflared-access-ssh-proxy`), fonts, and the input method. It also enables `programs.nix-ld` so mise's prebuilt binaries can run. Host configurations live in the private `infra-private` repository; desktops share `modules/desktop.nix`, and `docs/runbooks/desktop-setup.md` there walks a fresh laptop from the installer to this bootstrap.

Run the NixOS-only bootstrap from the checkout:

```bash
mkdir -p ~/repos
git clone https://github.com/kisepichu/dotfiles.git ~/repos/dotfiles
cd ~/repos/dotfiles
./scripts/bootstrap-nixos.sh
```

The bootstrap applies this chezmoi source non-interactively, which installs the declared mise tools (including Codex), the tmux and fish plugins, and the omp and Claude Code CLIs under `~/.local/bin`. Re-running it restores chezmoi-managed files to the repository state, so commit intentional local edits first. It does not perform any login or create credentials. At the end it warns about commands the NixOS configuration does not provide yet (add them, rebuild, and rerun the bootstrap).

On KDE Plasma, every `chezmoi apply` also sets these user settings with `run_after_38-configure-kde.sh.tmpl`: fcitx5 as the input method (only when none is selected), ComicShannsMono Nerd Font as the fixed-width font, no suspend on idle (AC and battery; lid close keeps its default), no screen lock on idle (the screen still dims and turns off; resume from sleep still locks), notification popups that hide after 2 seconds (ones the app marks persistent or critical still stay), and natural (reversed) two-finger scrolling on touchpads. The touchpad step goes through KWin, so it needs `chezmoi apply` to run inside the Plasma session. CapsLock → Right (the Karabiner mapping on macOS) comes from the NixOS configuration (keyd), not from here.

On a desktop, `gh auth login` during the runbook creates and uploads the GitHub SSH key. On a server, create a dedicated GitHub key after the bootstrap:

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519_github_glaceon
cat ~/.ssh/id_ed25519_github_glaceon.pub
```

Register only the displayed public key in GitHub, then add this host entry to `~/.ssh/config`:

```sshconfig
Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/id_ed25519_github_glaceon
  IdentitiesOnly yes
```

```bash
chmod 600 ~/.ssh/config
ssh -T git@github.com
```

Complete the agent authentication manually on that machine:

```bash
codex login
claude login
cursor-agent login
# omp: start `omp`, then run /login
```

## Fresh macOS

This path is for a Windows/WSL-first workflow on a new Mac. It is separate from the WSL bootstrap.

```bash
xcode-select --install
mkdir -p ~/repos
git clone https://github.com/kisepichu/dotfiles.git ~/repos/dotfiles
cd ~/repos/dotfiles
./scripts/bootstrap-macos.sh
```

The bootstrap installs everything in the repo-root `Brewfile` with `brew bundle`; edit that file to add or remove Homebrew packages. `chezmoi apply` re-runs `brew bundle` whenever `Brewfile` changes. Docker runs on colima (`colima start`) with Homebrew's `docker`, `docker-compose`, and `docker-buildx`; Docker Desktop is not used.

The managed `~/.gitconfig` sets the personal identity and commit signing, then includes the unmanaged `~/.gitconfig.local` for machine- or work-specific settings such as `includeIf` identities and credential helpers.

After the script completes, open Karabiner-Elements once and grant the permissions requested by macOS.

Detailed notes: `docs/macos-initial-setup.md`

## Fresh WSL Ubuntu

1. Install WSL and Ubuntu from Windows.

   ```powershell
   wsl --install -d Ubuntu
   ```

2. Update WSL, then open the Ubuntu shell.

   ```powershell
   wsl --update
   ```

3. Clone this repository in WSL.

   ```bash
   sudo apt-get update
   sudo apt-get install -y git
   mkdir -p ~/repos
   git clone https://github.com/kisepichu/dotfiles.git ~/repos/dotfiles
   cd ~/repos/dotfiles
   ```

4. Run the WSL bootstrap.

   ```bash
   ./scripts/bootstrap-wsl-ubuntu.sh
   ```

5. Restart the shell after the bootstrap changes the default shell to fish.

   ```bash
   exec fish -l
   ```

## Docker Engine On WSL

Install Docker Engine directly inside WSL Ubuntu when container-based project work is needed.

Docker Engine expects systemd in WSL. Current Ubuntu installs through `wsl --install` should use systemd by default; verify it when needed:

```bash
cat /proc/1/comm
```

If the output is not `systemd`, enable it inside the distro and restart WSL:

```bash
sudoedit /etc/wsl.conf
```

Add or update this section while preserving any existing settings:

```ini
[boot]
systemd=true
```

```powershell
wsl --terminate Ubuntu
```

Replace `Ubuntu` with the distro name when it differs.

```bash
cd ~/repos/dotfiles
./scripts/install-docker-engine-wsl.sh
```

The script prompts before adding your user to the `docker` group. Accept only if you want to run Docker without `sudo`; Docker daemon access is effectively root-equivalent inside the WSL distro.

Then close and reopen the WSL session if you accepted the group change. Verify the install:

```bash
docker run --rm hello-world
docker compose version
```

If you declined the group change, use `sudo` for daemon access:

```bash
sudo docker run --rm hello-world
docker compose version
```

The script follows Docker's official Ubuntu apt repository flow and installs `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, and `docker-compose-plugin`.

## RME Babyface Reset On WSL

`rme-reset` recovers the RME Babyface Pro on the Windows host when audio crackles or stops, without breaking a running DAW. `chezmoi apply` installs it on WSL only and copies `bin/Reset-RME.ps1` to `%USERPROFILE%\bin`. Each run shows one UAC prompt on the Windows desktop.

```bash
rme-reset
```

It picks the mode from what is running:

- **Live**: Studio One, or any process with the RME ASIO driver loaded, is running. It steps Buffer Size in Fireface USB Settings one notch larger and back, so the driver rebuilds its USB stream, then restarts Windows Audio (`Audiosrv`) for WDM playback such as the browser. It never restarts `AudioEndpointBuilder`: Windows MIDI Services (`midisrv`) depends on it, and restarting it kills Studio One's MIDI ports until Studio One restarts.
- **Full**: nothing is running. It closes TotalMix FX and the tray app, stops the audio services, and restarts the Babyface and the UM-ONE with `pnputil` like a USB replug, then starts everything again.

Studio One MIDI that is already dead only comes back with a Studio One restart: save, close Studio One, and run `rme-reset` again for the full reset. Exit code 2 means a device needs a physical replug: unplug the USB cable, wait 3 seconds, and plug it back in.

## OBS GPU Stall Watchdog On WSL

On this Windows host (RTX 2060 SUPER, 8 GB), crowded VRChat instances can freeze the whole desktop: a black screen, VRChat at 0 FPS, and no GPU reset by Windows. Each time, it recovered only after the OBS process was gone. `Watch-ObsGpuStall.ps1` waits for that and kills OBS (`obs64.exe`) instead of a person doing it. `chezmoi apply` installs it on WSL only: it copies `bin/Watch-ObsGpuStall.ps1` to `%USERPROFILE%\bin`, adds a Startup shortcut so it runs from logon, and restarts the running copy. It needs no UAC prompt.

It kills OBS only when all of these hold, then waits 15 minutes before it would kill again:

- VRChat's log has had no frame-rate line for 3 minutes. VRChat writes one every 10 seconds.
- VRChat's window has not answered for 3 polls in a row (10 seconds apart).
- VRChat uses under half a core: it is waiting on the GPU. A VRChat that hangs on its own keeps a core busy and is left alone.

Recordings are `.mkv`, so the file up to the kill stays playable; the replay buffer is lost. OBS can take several minutes to exit after the kill while the GPU is stuck. Events (start, each kill or hung VRChat left alone with its readings including VRAM in use, when OBS exited, when VRChat drew again) go to `%LOCALAPPDATA%\Watch-ObsGpuStall.log`. To see what it reads right now without acting:

```bash
# WSL may not have powershell.exe on PATH; the full path always works.
/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -Command '& "$env:USERPROFILE\bin\Watch-ObsGpuStall.ps1" -Once' </dev/null
```

## Nix (optional)

Nix is not part of the core bootstrap. Install it explicitly when a reproducible `nix develop` shell or optional Nix-managed tooling is wanted. The script uses the Determinate Nix Installer and supports macOS and WSL Ubuntu.

```bash
cd ~/repos/dotfiles
./scripts/install-nix.sh
```

On WSL, the script detects whether systemd is PID 1. If it is not (no `systemd=true` in `/etc/wsl.conf`), it installs with `--init none` so the install does not depend on a systemd-managed `nix-daemon`. For a systemd-managed daemon, enable systemd in WSL first (see the Docker section above).

Options:

- `NIX_INSTALL_NO_CONFIRM=1` runs the installer non-interactively.
- `NIX_INSTALL_DETERMINATE=1` installs Determinate Nix instead of upstream Nix.

Open a new shell after installing; `conf.d/nix.fish` sources the nix profile automatically. To uninstall a Determinate install:

```bash
/nix/nix-installer uninstall
```

On macOS, `agenix` (used to edit secrets in the NixOS configuration) is installed into the Nix profile:

```bash
nix profile install github:ryantm/agenix
```

## Rust

Rust is managed by `mise` (declared in `~/.config/mise/config.toml`). After `chezmoi apply`, `mise install` installs the toolchain and `run_onchange_after_45-rust-components.sh.tmpl` adds the `rust-analyzer` and `rust-src` components that neovim (rustaceanvim) needs. No manual step is required; open neovim in a Rust project and the LSP starts.

## Agent CLIs

`codex`, `claude`, `omp`, and `cursor-agent` are installed on every platform (macOS, WSL Ubuntu, NixOS) by `chezmoi apply`:

- `codex` is declared in the `mise` tool list (`~/.config/mise/config.toml`) and resolves to the `aqua:openai/codex` prebuilt release binary. Upgrade it with `mise up codex`.
- `omp`, `claude`, and `cursor-agent` are installed by `run_after_50-install-agent-clis.sh` from their upstream installers (`https://omp.sh/install`, `https://claude.ai/install.sh`, `https://cursor.com/install`) into `~/.local/bin`.

That script runs on every apply and skips any CLI already on `PATH`, because these binaries update themselves (`omp update`, Claude Code's built-in updater, `cursor-agent update`). Their versions are deliberately not pinned here. A failed download warns instead of aborting `chezmoi apply`, and the next apply retries it — which is why this is not a `run_once_` script.

Machines set up before this layout may hold a copy from an older channel. Remove it **before** the first apply, because the npm-installed `claude` occupies the same `~/.local/bin/claude` path the installer would create: the script sees it, skips the install, and the later `npm uninstall` then leaves Claude Code absent. If the cleanup already ran after an apply, just run `chezmoi apply` again.

```bash
# macOS
brew uninstall --cask codex
# NixOS (installed by the old bootstrap)
npm --prefix ~/.local uninstall -g @openai/codex @anthropic-ai/claude-code
```

Authenticate once per machine; this repository stores no credentials.

```bash
codex login
claude login
cursor-agent login
# omp: start `omp`, then run /login
```

On macOS, `~/.tmux.conf` sets `PI_FORCE_IMAGE_PROTOCOL=sixel` for everything started inside tmux. omp's default there (Kitty images through tmux passthrough) puts images at the top-left of the screen and leaves pieces behind ([can1357/oh-my-pi#19396](https://github.com/can1357/oh-my-pi/issues/19396)); tmux draws SIXEL itself. New panes pick it up after `tmux source-file ~/.tmux.conf`. Remove the setting once omp chooses SIXEL inside tmux by itself.

`prefix f` in tmux opens an fzf popup over every pane and switches to the one picked. It matches `session:window.pane`, the window name, the pane's directory (`~/repos/foo`), and the pane title, not the pane's screen; the preview shows the screen. tmux's own `find-window` moves to `prefix F`. It matches a substring of the window name, the pane title, or the pane's visible screen, even in windows not on display, and when nothing matches it lists every window.

tmux-resurrect brings panes back after a reboot but not the omp sessions in them. `omp-panes` covers that:

```bash
omp-panes save          # before rebooting
omp-panes restore -n    # after tmux restored the panes: print what would be typed
omp-panes restore       # type `cd <dir> && omp <launch flags> --resume <session file>` into each pane
```

`save` records, per pane (`session:window.pane`, which resurrect restores as-is), the session file the running omp owns, its working directory, and its launch flags (`--profile`, `--model`, ...). Resume/continue/goal flags and positional prompts are dropped, so a restore never re-sends a prompt. `restore` only types into panes sitting at a shell prompt and skips the rest, so running it twice is safe. The record is `$XDG_STATE_HOME/omp-panes.json` (default `~/.local/state`). It needs `python3` 3.9+; on macOS it also uses `lsof`, on Linux it reads `/proc`.

omp keeps output already in tmux's history at the width it was drawn at (`tui.resizeScrollback: preserve`, set by `run_after_51-configure-omp.sh`), so resizing a pane repaints only the screen. `prefix z` on an omp pane runs `tmux-zoom` instead of a plain zoom: it also sends omp's display reset (Alt+L), which writes the whole transcript again at the new width, and holds the pane in copy mode until omp has written it, so tmux sends the terminal one screen instead of scrolling through the replay. Zooming in or out of a long session takes about a second, after which the whole history has the new width for copy mode; a pane that was in copy mode returns to it at the bottom. While omp runs a `!` command, that command gets the key instead, and the pane is left as a plain zoom after 2 seconds. It needs `python3`.

Each omp in tmux publishes its state (working, waiting for a human, done) on its pane, and supervisor's `sv` gathers it from this machine and its ssh hosts. `prefix a` lists those agents in a popup and `prefix M-n` jumps to the next one waiting for a human (the oldest first), switching the WezTerm tab when it runs on another host; the status line shows how many wait. Without `sv` installed, `prefix M-n` stays tmux's next-window-with-alert. See `docs/agent-attention.md`.

Agents may commit and push only where `git agent-guard` allows it: the repository's own `.git/config` sets `agent.allowCommit=true`, or leaves it unset and `origin` is under `kisepichu/`; `false` always forbids it. The commit skill asks it before committing. `~/.config/git/config` also runs it as a `prepare-commit-msg` and `pre-push` hook for any git process that has `CLAUDECODE`, `OMPCODE`, or `CODEX_THREAD_ID` set, so agents that skip the skill, or sign through a cached GPG passphrase, are stopped at commit, merge, rebase, cherry-pick, revert, and push. `--no-verify` does not skip `prepare-commit-msg`, but it does skip `pre-push`, and `git am --no-verify` and plumbing such as `git commit-tree` run no hook. The user's own commits from inside an agent (`!git commit`) are stopped as well.

The hook needs Git 2.54+, and older Git ignores it without a warning. fish on macOS moves Homebrew ahead of `/usr/bin` so the Brewfile's git wins over Apple's, WSL Ubuntu installs git from `ppa:git-core/ppa`, and NixOS needs a system git at least that new. Agent sessions started before the PATH change still run Apple's git until restarted.

## yazi

[yazi](https://yazi-rs.github.io/) is the terminal file manager on every platform. It is in the `mise` tool list and resolves to the `aqua:sxyazi/yazi` prebuilt release, which also ships `ya`.

- Shell: `y` (fish) starts yazi; quitting with `q` moves the shell to the directory yazi was in, `Q` quits without moving.
- Neovim: `<leader>fy` opens yazi at the current file and `<leader>fY` at the working directory (yazi.nvim). neo-tree stays on `<leader>e`.
- Inside yazi: `z` jumps to a directory with fzf, `Z` with zoxide, `s` searches file names with fd, `S` searches contents with rg, `o` opens with the OS default app.
- OS default app (`~/.config/yazi/yazi.toml`): macOS uses `open`; Linux uses `wslview` when it exists (WSL, from `wslu`) and `xdg-open` otherwise.

Image previews go through WezTerm's inline images protocol. Inside tmux they need `allow-passthrough` and the outer `TERM` / `TERM_PROGRAM`, which `~/.tmux.conf` sets. A running tmux server picks this up after a reload and a reattach:

```bash
tmux source-file ~/.tmux.conf
# detach (prefix d), then
tmux attach
```

Neovim's terminal has no graphics protocol, so yazi.nvim shows no images. On WSL, image previews need a path without ConPTY, which is why the Windows WezTerm opens WSL over SSH (`docs/wezterm.md`).

## Neovim PHP And Diffview

phpactor does not support Diffview's `diffview:` URI scheme. Its LSP activation excludes those virtual buffers, including editable Git index buffers whose `buftype` is empty. Normal PHP files and real working-tree files displayed inside Diffview keep their LSP support and existing workspace root detection.

## Neovim In Dev Containers

Use Neovim and this repository's Neovim config inside a project's dev container without changing the project. `dcup` (fish) runs `devcontainer up` with this repository as the dotfiles repository; the Dev Container CLI clones it into the container and runs `scripts/install-devcontainer-neovim.sh` once per container.

```fish
dcup                               # in the project directory
dcnvim                             # open Neovim in the container
dcup --remove-existing-container   # recreate the container to pick up dotfiles changes
```

The script installs Neovim, the tree-sitter CLI, Deno, ripgrep, fd, and the SKK dictionary, applies only `~/.config/nvim` with chezmoi (no `run_` scripts), and restores the plugins to `lazy-lock.json`. It supports apt-based (Debian/Ubuntu) glibc images, as root or with sudo. When the image moves `XDG_CONFIG_HOME` away from `~/.config`, it links `$XDG_CONFIG_HOME/nvim` to the applied config.

`devcontainer up` still succeeds when the install script fails, so check its output for `Neovim is ready in the dev container.` Plugin download errors (for example, a dropped connection to GitHub) do not fail the script either. The script is safe to run again inside the container; it puts `lazy-lock.json` back and restores the plugins to it:

```bash
~/dotfiles/scripts/install-devcontainer-neovim.sh
```

The container gets the pushed config; edits made inside it stay in the container. To try unmerged changes, mount a local checkout into the container from the project side and point `dcup` at the container path, for example `DCUP_DOTFILES_REPOSITORY=/path/in/container dcup`. The CLI clones the checked-out branch of that path.

Project-specific settings, such as publishing the UI port that the CLI does not forward or mounting credentials (`~/.wakatime.cfg`), stay in the project's local, git-ignored configuration.

## Validation

Before committing, run:

```bash
prek run --all-files
```

If `prek` is not available, run:

```bash
pre-commit run --all-files
```

Run the PHP/Diffview LSP regression test with Neovim 0.11+; it does not require installed plugins or phpactor:

```bash
nvim --headless -u NONE -i NONE -n -l scripts/test-nvim-phpactor.lua
```
