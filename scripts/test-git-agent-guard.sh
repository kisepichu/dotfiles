#!/usr/bin/env bash
# Check git-agent-guard's decisions, and that ~/.config/git/config's hook stops
# an agent's commit, merge, rebase, cherry-pick, and push in a denied repository
# while the user's own commits pass. The hook part needs Git 2.54+.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
test_tmp=$(mktemp -d "${TMPDIR:-/tmp}/git-agent-guard-test.XXXXXX")
trap 'rm -rf "$test_tmp"' EXIT

# Run apart from the user's git config, the hook environment of a commit that
# runs this test, and the agent that may have started it.
while IFS= read -r var; do unset "$var"; done < <(env | sed -n 's/^\(GIT_[A-Za-z0-9_]*\)=.*/\1/p')
unset CLAUDECODE OMPCODE CODEX_THREAD_ID
export HOME="$test_tmp/home" XDG_CONFIG_HOME="$test_tmp/home/.config" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.test
mkdir -p "$HOME/.local/bin" "$XDG_CONFIG_HOME/git"
cp "$repo_root/dot_local/bin/executable_git-agent-guard" "$HOME/.local/bin/git-agent-guard"
cp "$repo_root/dot_config/git/config" "$XDG_CONFIG_HOME/git/config"
export PATH="$HOME/.local/bin:$PATH"

fail() {
  echo "not ok - $*" >&2
  exit 1
}

repos="$test_tmp/repos"
new_repo() { # new_repo <name> [origin-url]
  git init -q -b main "$repos/$1"
  if [ -n "${2-}" ]; then git -C "$repos/$1" remote add origin "$2"; fi
}

expect() { # expect <allowed|denied> <name> <description> [git option...]
  local want=$1 name=$2 desc=$3 out rc
  shift 3
  out=$(cd "$repos/$name" && git "$@" agent-guard) && rc=0 || rc=$?
  case "$want:$rc" in
    allowed:0 | denied:1) ;;
    *) fail "$desc: want $want, got exit $rc: $out" ;;
  esac
  [[ $out == "$want ("* ]] || fail "$desc: want $want, got: $out"
  echo "ok - $desc: $out"
}

new_repo scp git@github.com:kisepichu/x.git
new_repo https https://github.com/kisepichu/x
new_repo ssh ssh://git@github.com:22/kisepichu/x.git
new_repo other git@github.com:other/x.git
new_repo prefix https://github.com/kisepichu-x/x
new_repo none
new_repo local ../bare.git
new_repo opt-in git@github.com:other/x.git
git -C "$repos/opt-in" config agent.allowCommit true
new_repo opt-out git@github.com:kisepichu/x.git
git -C "$repos/opt-out" config agent.allowCommit false
new_repo invalid git@github.com:kisepichu/x.git
git -C "$repos/invalid" config agent.allowCommit maybe

expect allowed scp "scp-like origin under kisepichu"
expect allowed https "https origin under kisepichu"
expect allowed ssh "ssh:// origin with a port under kisepichu"
expect denied other "origin under another owner"
expect denied prefix "owner that only starts with kisepichu"
expect denied none "no origin"
expect denied local "local-path origin"
expect allowed opt-in "agent.allowCommit=true under another owner"
expect denied opt-out "agent.allowCommit=false under kisepichu"
expect denied invalid "non-boolean agent.allowCommit"
expect denied other "git -c agent.allowCommit=true" -c agent.allowCommit=true
expect denied other "git -c remote.origin.url under kisepichu" -c remote.origin.url=git@github.com:kisepichu/x.git

read -r major minor < <(git --version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/')
if ((major < 2 || (major == 2 && minor < 54))); then
  echo "skip - the hook checks need Git 2.54+ ($(git --version))"
  exit 0
fi

blocked() { # blocked <agent-variable> <description> <command...>
  local var=$1 desc=$2 out
  shift 2
  if out=$(env "$var=1" "$@" 2>&1); then fail "$desc: succeeded with $var set"; fi
  [[ $out == *"git-agent-guard: AI agents may not commit or push"* ]] || fail "$desc: failed without the guard: $out"
  echo "ok - $desc is blocked with $var set"
}

passes() { # passes <description> <command...>
  local desc=$1 out
  shift
  out=$("$@" 2>&1) || fail "$desc: $out"
  echo "ok - $desc"
}

git init -q --bare "$test_tmp/bare.git"
cd "$repos/other"
passes "the user's commit with the hook installed" git commit -q --allow-empty -m c1
# Real changes on both branches, so merge, rebase, and cherry-pick each have a commit to write.
git checkout -q -b side
echo s >s && git add s && git commit -q -m s1
git checkout -q main
echo f >f && git add f && git commit -q -m c2

blocked CLAUDECODE "commit --no-verify" git commit -q --no-verify --allow-empty -m agent
blocked OMPCODE "merge --no-verify" git merge -q --no-edit --no-verify side
git merge --abort
git checkout -q side
blocked CODEX_THREAD_ID "rebase --no-verify" git rebase -q --no-verify main
git rebase --abort
git checkout -q main
blocked CLAUDECODE "cherry-pick" git cherry-pick side
git cherry-pick --abort
blocked CLAUDECODE "push" git push -q "$test_tmp/bare.git" main
git worktree add -q -b wt "$repos/other-wt"
blocked CLAUDECODE "commit in a linked worktree" git -C "$repos/other-wt" commit -q --allow-empty -m agent
passes "the user's merge" git merge -q --no-edit side
passes "the user's push" git push -q "$test_tmp/bare.git" main

cd "$repos/scp"
passes "an agent's commit under kisepichu" env CLAUDECODE=1 git commit -q --allow-empty -m agent
