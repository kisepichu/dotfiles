#!/usr/bin/env bash
# The omp extension dot_omp/private_agent/extensions/tmux-agent-state.ts, driven
# through omp's extension events by scripts/test-tmux-agent-state.ts against a
# throwaway tmux server.
set -euo pipefail

for tool in bun tmux; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "$tool is required for this check" >&2
    exit 1
  fi
done

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
socket="tmux-agent-state-test-$$"

cleanup() {
  tmux -L "$socket" kill-server 2>/dev/null || true
}
trap cleanup EXIT

tmux -L "$socket" -f /dev/null new-session -d -s agent-state 'sleep 600'
socket_path=$(tmux -L "$socket" display-message -p -t agent-state '#{socket_path}')
pane=$(tmux -L "$socket" display-message -p -t agent-state '#{pane_id}')

# The extension's tmux finds the server through $TMUX, as in a real pane. Set
# it before bun starts: Bun.spawn hands children the environment bun started
# with, not later changes to process.env.
env -u OMP_TMUX_AGENT_STATE_OWNER \
  TMUX="$socket_path,0,0" TMUX_PANE="$pane" TMUX_AGENT_STATE_TEST_SOCKET="$socket_path" \
  bun "$repo_root/scripts/test-tmux-agent-state.ts"
