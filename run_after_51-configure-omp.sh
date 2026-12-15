#!/usr/bin/env bash
# omp user settings. omp rewrites ~/.omp/agent/config.yml itself (setup state,
# account policies with machine-local identity), so set single keys with
# `omp config set` instead of managing the file. Runs on every apply after
# run_after_50 installs omp, and writes a key only when its value differs, so
# a value changed in /settings comes back on the next apply.
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

if ! command -v omp >/dev/null 2>&1; then
  exit 0
fi

set_setting() {
  if [ "$(omp config get "$1")" != "$2" ]; then
    omp config set "$1" "$2" >/dev/null
  fi
}

# On a width change, such as a tmux zoom, repaint only the screen instead of
# clearing the pane's history and replaying the whole transcript at the new
# width, which tmux scrolls through on the terminal for seconds in a long
# session. Earlier output keeps the width it was drawn at; prefix + z on an omp
# pane redraws it at the new width (~/.local/bin/tmux-zoom).
set_setting tui.resizeScrollback preserve

# Do not predict the next message as ghost text in the empty composer after
# each turn: it pre-fills a reply nobody asked for, and every prediction is one
# more billed request over the whole conversation.
set_setting composer.predictions false
