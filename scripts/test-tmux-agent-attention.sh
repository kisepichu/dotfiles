#!/usr/bin/env bash
# omp agent attention parts of dot_tmux.conf (docs/agent-attention.md), driven
# through an attached client with a fake ~/.local/bin/sv:
#   * set-titles sends the outer terminal "<host_short>:<session>:<window>",
#     which wezterm.lua matches to find the tab of a host.
#   * prefix + a opens `sv pick` in a popup with the client tty and pane id,
#     and only shows a message when sv is not installed.
#   * prefix + M-n runs `sv jump --next` and falls back to tmux's own
#     `next-window -a` when sv fails or is not installed.
#   * focusing a pane turns @agent_state done:<epoch> into idle:<now> and
#     leaves other states alone; the nvim auto zoom hook still runs, and a
#     reload does not duplicate the hooks.
#   * status-right shows @sv_waiting.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
config="$repo_root/dot_tmux.conf"
test_tmp=$(mktemp -d "${TMPDIR:-/tmp}/tmux-agent-attention-test.XXXXXX")
socket="tmux-agent-attention-test-$$"
terminal_log="$test_tmp/terminal.log"
sv_log="$test_tmp/sv.log"
sv_status="$test_tmp/sv.status"

cleanup() {
  tmux -L "$socket" kill-server 2>/dev/null || true
  wait 2>/dev/null || true
  rm -rf "$test_tmp"
}
trap cleanup EXIT

# tpm reads ~/.tmux.conf, and tmux-resurrect / tmux-continuum would restore and
# save real sessions under the real HOME. Run the server with a throwaway HOME
# whose .tmux.conf is this repository's config.
mkdir -p "$test_tmp/home/.tmux" "$test_tmp/home/.local/bin" "$test_tmp/bin"
ln -s "$config" "$test_tmp/home/.tmux.conf"
if [[ -d $HOME/.tmux/plugins ]]; then
  ln -s "$HOME/.tmux/plugins" "$test_tmp/home/.tmux/plugins"
fi

# Fake sv: record the arguments, exit with the status in $sv_status.
fake_sv="$test_tmp/home/.local/bin/sv"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexit "$(cat "%s")"\n' "$sv_log" "$sv_status" >"$fake_sv"
chmod +x "$fake_sv"
echo 0 >"$sv_status"
: >"$sv_log"

# A pane whose foreground command is named nvim, for the auto zoom hook: a copy
# of bash waiting in a builtin. Not a copy of sleep, which is a multi-call
# coreutils binary on NixOS and would not run under another name.
cp "$(type -P bash)" "$test_tmp/bin/nvim"

# SHELL=/bin/sh: tmux runs pane commands with the login shell, and fish under
# the throwaway HOME prints mise warnings.
HOME="$test_tmp/home" PATH="$test_tmp/bin:$PATH" SHELL=/bin/sh tmux -L "$socket" -f "$config" \
  new-session -d -s agent -n main -x 120 -y 30 'sleep 600'
t() { tmux -L "$socket" "$@"; }

# A client big enough for the popup and five panes.
attach="stty rows 50 cols 160; exec tmux -L $socket attach-session -t agent"
if script --version 2>&1 | grep -Fq 'util-linux'; then
  TERM=xterm-256color script -q -e -f -c "$attach" "$terminal_log" </dev/null >/dev/null &
elif [[ $(uname -s) == Darwin ]]; then
  TERM=xterm-256color script -q -F "$terminal_log" sh -c "$attach" </dev/null >/dev/null &
else
  printf 'unsupported script implementation on %s\n' "$(uname -s)" >&2
  exit 1
fi

client=
for _ in $(seq 50); do
  client=$(t list-clients -F '#{client_name}' 2>/dev/null | sed -n 1p)
  [[ -n $client ]] && break
  sleep 0.1
done
if [[ -z $client ]]; then
  printf 'tmux client did not attach\n' >&2
  exit 1
fi
client_tty=$(t list-clients -F '#{client_tty}' | sed -n 1p)

failures=0
fail() {
  printf 'not ok - %s\n' "$1" >&2
  failures=$((failures + 1))
}

# wait_for <description> <command...>: retry the command for up to 5 seconds.
wait_for() {
  local description=$1
  shift
  for _ in $(seq 50); do
    if "$@"; then
      return 0
    fi
    sleep 0.1
  done
  fail "$description"
}

keys() { # type keys as the attached client
  local key
  for key in "$@"; do
    t send-keys -c "$client" -K "$key"
  done
}

sv_called_with() { grep -Fxq -- "$1" "$sv_log"; }
format_is() { [[ $(t display -p -t "$1" "$2") == "$3" ]]; }
current_window() { t display -p -t agent '#{window_name}'; }
window_is() { [[ $(current_window) == "$1" ]]; }
log_has() { LC_ALL=C grep -aFq -- "$1" "$terminal_log"; }

# Titles -----------------------------------------------------------------------
host_short=$(t display -p '#{host_short}')
wait_for "outer terminal title is $host_short:agent:main" \
  log_has $'\033]0;'"$host_short:agent:main"$'\007'

# prefix + a ---------------------------------------------------------------------
pane=$(t display -p -t agent '#{pane_id}')
keys C-f a
wait_for "prefix + a runs sv pick with the client tty and pane" \
  sv_called_with "pick --client-tty $client_tty --pane $pane"

mv "$fake_sv" "$test_tmp/sv.off"
keys C-f a
wait_for "prefix + a without sv shows a message" log_has 'sv: ~/.local/bin/sv is not installed'
mv "$test_tmp/sv.off" "$fake_sv"

# prefix + M-n -------------------------------------------------------------------
# A window with a bell alert is where tmux's own M-n (next-window -a) goes.
# (respawn-window would select it, so recreate it in the background.)
ring() {
  t kill-window -t agent:alert 2>/dev/null || true
  t new-window -d -t agent -n alert "sh -c 'sleep 0.3; printf \"\\a\"; sleep 600'"
  wait_for "bell alert in window alert" format_is agent:alert '#{window_bell_flag}' 1
}
ring

: >"$sv_log"
keys C-f M-n
wait_for "prefix + M-n runs sv jump --next with the client tty and pane" \
  sv_called_with "jump --next --client-tty $client_tty --pane $pane"
sleep 0.3
window_is main || fail "prefix + M-n stays when sv jump --next succeeds (now on $(current_window), sv log: $(cat "$sv_log"))"

echo 1 >"$sv_status"
keys C-f M-n
wait_for "prefix + M-n falls back to next-window -a when sv jump fails" window_is alert
t select-window -t agent:main
echo 0 >"$sv_status"

ring
mv "$fake_sv" "$test_tmp/sv.off"
keys C-f M-n
wait_for "prefix + M-n falls back to next-window -a without sv" window_is alert
t select-window -t agent:main
mv "$test_tmp/sv.off" "$fake_sv"

# pane-focus-in --------------------------------------------------------------------
state() { t show-options -pqv -t "$1" @agent_state; }
split() { # print the id of a new pane in window main running $1
  t split-window -d -P -F '#{pane_id}' -t agent:main "$1"
  t select-layout -t agent:main tiled >/dev/null
}
before=$(date +%s)
done_pane=$(split 'sleep 600')
working_pane=$(split 'sleep 600')
plain_pane=$(split 'sleep 600')
t set-option -p -t "$done_pane" @agent_state done:100
t set-option -p -t "$working_pane" @agent_state working:100

t select-pane -t "$done_pane"
is_idle_now() {
  local value
  value=$(state "$done_pane")
  [[ $value =~ ^idle:([0-9]+)$ ]] && ((BASH_REMATCH[1] >= before))
}
wait_for "focus turns done:<epoch> into idle:<now>" is_idle_now

t select-pane -t "$working_pane"
t select-pane -t "$plain_pane"
sleep 0.5
[[ $(state "$working_pane") == working:100 ]] || fail "focus leaves working:100 (got '$(state "$working_pane")')"
[[ -z $(state "$plain_pane") ]] || fail "focus leaves an unset @agent_state unset"

# Reloading keeps the auto zoom hook at index 0 and this one at index 1 once.
t source-file "$config"
hooks=$(t show-hooks -g pane-focus-in)
if [[ $(grep -c '^pane-focus-in\[' <<<"$hooks") != 2 ]]; then
  fail "pane-focus-in has the auto zoom and agent hooks once each after a reload: $hooks"
fi

nvim_pane=$(split "$test_tmp/bin/nvim -c 'read -r _'")
t select-pane -t "$nvim_pane"
wait_for "focusing nvim still zooms the pane" format_is agent:main '#{window_zoomed_flag}' 1

# status-right ---------------------------------------------------------------------
t set-option -g @sv_waiting 3
[[ $(t display -p '#{E:status-right}') == *'wait 3'* ]] || fail "status-right shows @sv_waiting"
t set-option -g @sv_waiting ''
[[ $(t display -p '#{E:status-right}') != *wait* ]] || fail "status-right hides an empty @sv_waiting"

if ((failures > 0)); then
  exit 1
fi
printf 'ok - tmux agent attention: titles, prefix + a / M-n, done -> idle on focus, @sv_waiting\n'
