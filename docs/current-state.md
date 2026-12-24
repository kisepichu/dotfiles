# Current State

Last updated: 2026-12-13

## Summary

This repository is a public chezmoi source tree for a new Windows PC with WSL Ubuntu, with separate macOS and NixOS bootstrap paths. The NixOS path consumes system-provided `git`, `curl`, and `mise`, then applies the shared chezmoi source. Applying the source installs the agent CLIs at user level on every platform: Codex through `mise`, omp, Claude Code, and Cursor Agent through their upstream installers.

Implemented and committed:

- Agent workflows for Claude Code and Codex
- `prek`/`pre-commit` hooks with `secretlint`
- Tooling strategy and Nix adoption policy
- Inventory of old/current dotfiles
- Managed `fish` config
- Managed `tmux` config (truecolor + OSC 52 clipboard pass-through, including nested tmux)
- Managed LazyVim-based `nvim` config
- Managed `mise` config
- Managed `starship` prompt config and `zoxide` activation
- Managed WezTerm config: chezmoi target on macOS (`darwin` only via `.chezmoiignore`), copied to `%USERPROFILE%\.wezterm.lua` from WSL; on Windows it opens WSL over SSH (`docs/wezterm.md`)
- Managed GlazeWM config and `Win+Space` AutoHotkey window picker for the Windows host, copied to `%USERPROFILE%\.glzr\glazewm\` from WSL (`docs/window-manager-windows.md`)
- Managed Neru config (keyboard hints and grids for the mouse) for the Windows host, copied to `%APPDATA%\neru\config.toml` from WSL; hotkeys moved to `Ctrl+Alt` (`docs/neru.md`)
- WSL Ubuntu / macOS / NixOS bootstrap scripts
- Repo-root `mise.toml` so bootstrap activates `chezmoi` without mise's inactive-tool warning
- Optional WSL Ubuntu Docker Engine install script
- Windows-friendly Karabiner-Elements profile (including fn+Shift+Space → F13 for WezTerm QuickSelect)

Recent landed work (since 2026-07-26):

- NixOS bootstrap hardening (repeatable apply, avoid Node source builds)
- tmux terminal capability fixes and regression tests
- WezTerm QuickSelect routed around macOS input-source interception via Karabiner F13
- Bootstrap scripts install/exec `chezmoi` from repo `mise.toml` (no `chezmoi@VERSION`)
- TASK-007..013 and TASK-015 moved under `tasks/done/`; open follow-ups remain in `tasks/` (TASK-014 e2e, TASK-016 Mac verification)
- Session design/plans under `docs/superpowers/{specs,plans}/` are kept as history
- Agent CLIs unified across platforms: Codex via the `mise` tool list, omp, Claude Code, and Cursor Agent via `run_after_50-install-agent-clis.sh` (installs only what is missing; all self-update)
- macOS Homebrew packages consolidated into the repo-root `Brewfile`, applied with `brew bundle` by both `scripts/bootstrap-macos.sh` and `run_onchange_before_12-install-homebrew-packages.sh.tmpl` (re-runs when `Brewfile` changes)
- macOS Docker runs on colima with Homebrew's `docker`, `docker-compose`, and `docker-buildx`; `run_after_28-link-docker-cli-plugins.sh.tmpl` links the plugins where the docker CLI finds them
- Managed `~/.gitconfig` (macOS only) that includes the unmanaged `~/.gitconfig.local`, and a shared global ignore at `~/.config/git/ignore`
- `~/.config/git/config` runs `git-agent-guard` as a `prepare-commit-msg` / `pre-push` hook (Git 2.54+), so agents cannot commit, merge, rebase, cherry-pick, revert, or push outside personal repositories even without the commit skill; fish on macOS puts Homebrew's git ahead of Apple's, and WSL Ubuntu takes git from `ppa:git-core/ppa`
- yazi file manager on every platform via `mise`: fish `y` (cd on quit), yazi.nvim next to neo-tree, OS openers that use `wslview` on WSL, and tmux passthrough for image previews
- tmux copy mode yanks via OSC 52 only (tmux-yank and the `clip.exe` pipe removed: clip.exe garbled UTF-8 on WSL), vim-like text objects (`viw`, `vi"`, `va(`, ...), regression test `scripts/test-tmux-copy-mode.sh`
- WezTerm QuickSelect URL pattern no longer swallows a closing `)` / trailing punctuation; Windows WezTerm config is now repo-managed (WSL `chezmoi apply` copies it to `%USERPROFILE%\.wezterm.lua`) and `default_domain` follows the default WSL distro
- tmux test scripts run the server with a throwaway HOME so tpm / resurrect / continuum never touch real session data
- omp repaints only the screen on a width change such as a tmux zoom (`tui.resizeScrollback: preserve`, set by `run_after_51-configure-omp.sh`); output from before keeps its old width, except that `prefix z` on an omp pane redraws it at the new width out of sight in copy mode (`~/.local/bin/tmux-zoom`)
- omp no longer predicts the next message as ghost text in the empty composer (`composer.predictions: false`, set by `run_after_51-configure-omp.sh`)
- omp inside tmux on macOS draws images as SIXEL (`PI_FORCE_IMAGE_PROTOCOL` in `~/.tmux.conf`) until omp fixes misplaced Kitty images under tmux ([can1357/oh-my-pi#19396](https://github.com/can1357/oh-my-pi/issues/19396))
- `develop` retired after the last release (#57): feature branches merge into `main` directly
- The Windows WezTerm opens WSL with its built-in SSH client (`SSH:wsl` over `127.0.0.1:22`) instead of the WSL domain, whose bundled pre-1.22 ConPTY drops image escape sequences; `wezterm.lua` starts WSL at GUI startup, and `run_onchange_after_37-setup-windows-wezterm-ssh.sh.tmpl` writes the key, known_hosts, the `Host wsl` block and `instanceIdleTimeout=-1` in `.wslconfig` so WSL keeps running without a `wsl.exe` session (#65)

## Important State

The source tree is ahead of the current home directory.

`tasks/done/TASK-001-core-tools-import.md` is complete. Phase 3 bootstrap verification has passed on a fresh WSL Ubuntu instance.

The bootstrap/apply path has been updated after fresh WSL testing found two issues:

- standalone `chezmoi apply` used the upstream default `~/.local/share/chezmoi` source before this repo installed a managed chezmoi config
- `starship` and `zoxide` could remain missing if they were added to `dot_config/mise/config.toml` after the previous `run_onchange` script had already run

Both were fixed before the fresh WSL confirmation.

`chezmoi --source . apply` may not have been run on the primary work machine after importing `fish`, `tmux`, `nvim`, and `mise`.

Expected `chezmoi --source . status` differences:

- `~/.claude/skills/commit/SKILL.md` if the local installed skill has not been reapplied after source updates
- run script sources: `run_once_before_10-install-apt-packages.sh.tmpl`, `run_once_before_15-install-mise.sh.tmpl`, `run_once_before_20-install-tmux-plugin-manager.sh`, `run_onchange_after_40-mise-install.sh.tmpl`, `run_after_50-install-agent-clis.sh`
- `~/.config/fish/*`
- `~/.config/mise/config.toml`
- `~/.config/nvim/*`
- `~/.config/starship.toml`
- `~/.tmux.conf`

This is not a repo inconsistency. It means the source has been prepared but not applied to the current machine.

Applying on the current machine will:

- replace the old `~/.tmux.conf` symlink to `../dotfiles` with a managed file
- update `~/.config/fish/config.fish` so it no longer sources `~/.bashrc`
- set `BROWSER=wslview` on WSL when `wslview` exists
- update `~/.config/mise/config.toml`
- install user-level `starship` and `zoxide` through `mise install`
- install `~/.config/starship.toml` and enable the `z` command through fish `zoxide init`
- run chezmoi run scripts, including apt package install and `mise install`

Do not run `chezmoi --source . apply` casually if you do not want apt/mise changes on the current machine.

## Managed By Chezmoi

Agent workflow:

- `~/.claude/skills/commit/SKILL.md` (staging with `git add` is allowed in any repo; committing and pushing only when `git agent-guard` allows it: `origin` is under `kisepichu/` or the repo's `.git/config` sets `agent.allowCommit true`, and `false` always forbids them)
- `~/.local/bin/git-agent-guard` (the commit skill's check, and the hook `~/.config/git/config` registers for processes with `CLAUDECODE`, `OMPCODE`, or `CODEX_THREAD_ID` set)
- `~/.claude/skills/manager/SKILL.md` (runs parallel tmux-pane agent development as the manager role: delegates to orchestrators via nested `omp` panes up to 3 layers deep, resolves escalations, and leaves project-specific mechanics unfixed)
- `~/.codex/skills/{commit,manager}` and `~/.omp/agent/skills/{commit,manager}` as symlinks to the matching `~/.claude/skills/*` (omp's user-level native skill root; it does not read `~/.claude/skills` unless the `claude` provider is enabled)
- `.chezmoiremove` deletes the retired `pr`, `pr-review`, `review`, `spec-setup`, `setup-pr-review-workflow`, `skill-improvement` skills and the `spec-*` Claude commands from existing machines
- `~/.local/bin/tmux-zoom` (what `prefix z` runs on an omp pane: zooms, sends omp's display reset Alt+L, and holds the pane in copy mode until omp has rewritten the transcript at the new width, so tmux does not scroll the replay through on the terminal)
- `~/.local/bin/omp-panes` records the omp session open in each tmux pane (`omp-panes save`) and reopens it in the same pane after tmux-resurrect restores the panes (`omp-panes restore`); macOS and Linux
- `~/.config/chezmoi/chezmoi.toml` with `~/repos/dotfiles` as the default source

Core tools:

- `~/.config/fish/config.fish`
- `~/.config/fish/fish_plugins`
- `~/.config/fish/conf.d/nix.fish`
- `~/.config/fish/conf.d/rustup.fish`
- `~/.config/fish/functions/dcnvim.fish`
- `~/.config/fish/functions/dcup.fish`
- `~/.config/fish/functions/loadenv.fish`
- `~/.config/fish/functions/y.fish`
- `~/.tmux.conf`
- `~/.tmux/new-session`
- `~/.config/nvim/init.lua`
- `~/.config/nvim/lazy-lock.json`
- `~/.config/nvim/lazyvim.json`
- `~/.config/nvim/stylua.toml`
- `~/.config/nvim/.neoconf.json`
- `~/.config/nvim/lua/config/*.lua`
- `~/.config/nvim/lua/plugins/*.lua`
- `~/.config/mise/config.toml`
- `~/.config/starship.toml`
- `~/.config/git/config`
- `~/.config/git/ignore`
- `~/.config/yazi/yazi.toml`
- `~/.config/iamb/config.toml` (Beeper profile, macros, downloads dir, iTerm2 image previews so ssh hosts do not pick Kitty, which WezTerm draws as boxes; see infra-private `docs/runbooks/leafeon-matrix-bridges.md`)
- `~/.config/mxt/config.toml` (Beeper account, public read receipts, `wslview` opener on WSL; mise installs mxt except on NixOS)

Run scripts:

- `run_once_before_10-install-apt-packages.sh.tmpl`
- `run_onchange_before_12-install-homebrew-packages.sh.tmpl` (macOS, `brew bundle` from `Brewfile`)
- `run_once_before_15-install-mise.sh.tmpl`
- `run_once_before_20-install-tmux-plugin-manager.sh`
- `run_onchange_after_27-install-fish-plugins.sh.tmpl`
- `run_onchange_after_35-install-windows-wezterm-config.sh.tmpl` (WSL, copies the WezTerm config to the Windows host)
- `run_onchange_after_36-install-windows-glazewm-config.sh.tmpl` (WSL, copies the GlazeWM config and window picker to the Windows host, reloads GlazeWM when its config changed, restarts the Win key mask when it changed, and reports missing host setup)
- `run_onchange_after_37-setup-windows-wezterm-ssh.sh.tmpl` (WSL, sets up the SSH path the Windows WezTerm opens WSL with: key, `authorized_keys` line, known_hosts, `Host wsl` in `%USERPROFILE%\.ssh\config`, `instanceIdleTimeout=-1` in `%USERPROFILE%\.wslconfig`)
- `run_onchange_after_42-install-windows-neru-config.sh.tmpl` (WSL, copies the Neru config to the Windows host, validates it, and reloads a running daemon)
- `run_after_28-link-docker-cli-plugins.sh.tmpl` (macOS)
- `run_onchange_after_40-mise-install.sh.tmpl`
- `run_after_50-install-agent-clis.sh`
- `run_after_51-configure-omp.sh` (sets single omp settings with `omp config set`, since omp rewrites `~/.omp/agent/config.yml` itself: `tui.resizeScrollback: preserve`, so a tmux zoom repaints only the screen instead of replaying the whole transcript; `composer.predictions: false`, so no predicted reply is pre-filled in the composer)

Optional scripts:

- `scripts/install-docker-engine-wsl.sh` installs Docker Engine inside WSL Ubuntu from Docker's official apt repository.
- `scripts/install-devcontainer-neovim.sh` installs Neovim and applies this repository's Neovim config inside a dev container; `dcup` passes it to `devcontainer up` as the dotfiles install command.
- `scripts/bootstrap-macos.sh` installs Homebrew and the `Brewfile` packages, mise, applies this chezmoi source (via repo `mise.toml` + `--force`), and runs conservative macOS defaults.
- `scripts/bootstrap-nixos.sh` applies this chezmoi source on NixOS using system-provided mise and installs the declared mise tools; the agent CLIs come from the shared chezmoi run scripts, and no login is performed.
- `scripts/bootstrap-wsl-ubuntu.sh` installs mise if needed, applies this chezmoi source from repo `mise.toml`, and prints fish/`chsh` hints when possible.
- `scripts/configure-macos-defaults.sh` applies macOS defaults for key repeat, Finder, Dock, trackpad tap-to-click, and Mission Control Ctrl+Arrow hotkeys that steal tmux pane swaps.

macOS:

- `~/.config/karabiner/karabiner.json`
- `~/.config/wezterm/wezterm.lua`
- `~/.gitconfig` (machine-specific settings go in the unmanaged `~/.gitconfig.local`)

## Decisions

- The README bootstrap flow is the supported fresh WSL setup path. `chezmoi init --apply` is not being pursued as an additional shortcut because the bootstrap script already installs the required user-local tools and applies this source tree.
- Docker Engine remains optional and outside the core bootstrap. Use `scripts/install-docker-engine-wsl.sh` when container-based project work is needed.

## Repo-Only Files

These are intentionally excluded by `.chezmoiignore`:

- `AGENTS.md`
- `README.md`
- `mise.toml` (repo bootstrap pin; user tools live in `~/.config/mise/config.toml`)
- `docs/`
- `tasks/`
- `scripts/`
- `.pre-commit-config.yaml`
- `.secretlintrc.json`

## Validation Already Done

Previously passed:

- `prek run --all-files`
- `fish -n dot_config/fish/config.fish`
- `fish_indent --check dot_config/fish/config.fish`
- `mise exec chezmoi -- chezmoi --version`
- `tmux -f dot_tmux.conf start-server ; source-file -n dot_tmux.conf`
- `env XDG_CONFIG_HOME="$PWD/dot_config" XDG_STATE_HOME=/tmp/dotfiles-nvim-state XDG_CACHE_HOME=/tmp/dotfiles-nvim-cache nvim --headless '+lua require("config.lazy")' '+quitall'`
- rendered shell syntax checks for chezmoi scripts with `chezmoi --source . execute-template ... | bash -n`
- `scripts/install-docker-engine-wsl.sh` on a test WSL distro after enabling systemd
- rerun of `scripts/install-docker-engine-wsl.sh` on the test WSL distro with `ADD_USER_TO_DOCKER_GROUP=1` after Docker was already installed
- `docker run --rm hello-world` and `docker compose version` as the normal user on the test WSL distro

Verified on `glaceon` (NixOS 25.11) on 2026-07-26:

- `scripts/bootstrap-nixos.sh` completed successfully and completed again on rerun.
- `nvim --headless` loaded the managed LazyVim configuration.
- `tmux` loaded the managed configuration in an isolated server.
- `codex --version` and `claude --version` both completed successfully.

Not yet done:

- Full end-to-end verification for Claude PR-review Actions path (TASK-014).
- Remaining Mac hardware checks for TASK-016 (pane swap / auto-zoom / QuickSelect after Karabiner F13 change).
- Decide whether to keep `tasks/` long-term or standardize on superpowers plans/specs (see issue #31).

## Next Steps

1. If applying locally, run `chezmoi --source . diff` and inspect carefully.
2. Run `chezmoi --source . apply` only when apt/mise side effects are acceptable.
3. For Docker work, run `scripts/install-docker-engine-wsl.sh` inside WSL Ubuntu and restart WSL before using `docker` without `sudo`.
4. After apply, verify:
   - `fish -n ~/.config/fish/config.fish`
   - `fish -lic 'type starship; type zoxide; type z'`
   - `starship print-config >/dev/null`
   - `tmux source-file ~/.tmux.conf`
   - `nvim --headless '+lua require("config.lazy")' '+quitall'`
   - `mise ls starship zoxide`
5. Consider adding `gitleaks` in addition to `secretlint`.
6. Continue Phase 4 template/private config cleanup.
7. Resolve issue #31 (task workflow vs superpowers).
