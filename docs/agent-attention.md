# omp の人間待ちを集めて飛ぶ

手元 (WSL) と ssh 先の tmux で動く omp の状態 (作業中 / 人間待ち / 終了) を 1 か所で
見て、1 キーで一番古い人間待ちの pane に飛ぶ。ssh 先なら、その tmux の pane の選択
と、WezTerm のそのマシンのタブへの切り替えまで行う。tmux と omp の使い方は変わらない。

4 つの部品でできている。

| 部品 | 場所 | 役割 |
|---|---|---|
| omp extension | `dot_omp/private_agent/extensions/tmux-agent-state.ts` | 自分の tmux pane の option に状態を書く |
| sv (supervisor) | 別の repo。`~/.local/bin/sv` | 全ホストの状態を集め、一覧 (`sv pick`) と飛ぶ (`sv jump`) を受け持つ |
| tmux | `dot_tmux.conf` | binding、端末の title、focus での `done` → `idle`、status line |
| WezTerm | `dot_config/wezterm/wezterm.lua` | sv の合図でそのホストのタブに切り替える |

状態の源は omp が書く pane option だけで、画面の読み取りや `omp collab list` は使わない。
集めるのは sv daemon の既存の収集 (`SV_POLL` 秒ごと、ssh 先は ControlMaster) で、新し
い ssh の経路やデーモンは無い。

## 使い方

- **`prefix + a`**: popup に全ホストの agent の一覧を出す (`sv pick`)。人間待ちが古い順
  に上に並び、最初は一番古い人間待ちが選ばれている。Enter でそこに飛び、Esc で何もせ
  ず閉じる。
- **`prefix + M-n`**: 次の人間待ちに飛ぶ (`sv jump --next`)。今の pane が人間待ちなら
  古い順で次 (最後なら先頭)、そうでなければ一番古いもの。人間待ちが無い、daemon が止
  まっている、sv が入っていないときは tmux 既定の `M-n` (`next-window -a`。alert のあ
  る次の window) になる。
- status line の右に `wait N` (全ホストの人間待ちの数) が出る。0 なら出ない。

sv が入っていないホストでは、`prefix + a` は `sv: ~/.local/bin/sv is not installed`
と出すだけで、`prefix + M-n` は tmux 既定の動作のまま。

## 状態

omp の main session は、tmux の中 (`$TMUX_PANE` がある) で動いているとき、自分の pane
に次の option を書く。subagent と、同じ pane で omp から起動された omp (`omp -p` な
ど) は書かない。書き込みは裏で順に `tmux set-option -p` を走らせ、失敗は無視するので、
omp を待たせない。

| option | 値 |
|---|---|
| `@agent_state` | `<state>:<unix epoch 秒>`。state は `working` / `blocked` / `done` / `idle` |
| `@agent_status_text` | 1 行の説明 (100 文字まで)。依頼、質問、最後の返答など |
| `@agent_display_name` | omp の session 名。付くまでは空 |
| `@agent_session_id` | omp の session id |

**人間待ち** は `blocked` (ask、ツールの承認、plan の確認) と `done` (ターンが終わり、
まだ人間がその pane を見ていない)。background の job や subagent の結果を待つ間、retry
や compaction の間は run が続いているので `working` のまま。`working` の間は epoch を
5 分ごとに打ち直すので、古い `working` は後片付けせずに死んだ omp と分かる。`blocked`
と `done` の epoch は待ち始めの時刻のままで、sv はこれで古い順に並べる。omp が終わると
4 つとも消える。

形は tmux-ide の self-report と同じ (`@agent_state` の state と epoch) なので、後から
tmux-ide を試せる。ただし tmux-ide は 10 分より古い `blocked` を stale とみなすので、
長く待っている `blocked` は tmux-ide では stale に見える。

`done` は、人間がその pane に focus すると tmux の `pane-focus-in` hook が `idle:<今の
epoch>` に変える。focus したままの pane でターンが終わったときは、一度ほかの pane に移
って戻るまで人間待ちに残る。

## 集める

sv daemon は観測のたびに、手元と ssh 先の全 pane の上の option を取り、全ホストの agent
の一覧を作る。並びは人間待ちを epoch の古い順、次に `working`、`idle`、option の無い
agent の pane (`unknown`)。daemon はこの一覧 (`@sv_agents`) と人間待ちの数
(`@sv_waiting`) を、手元と、つながっている全 ssh 先の tmux の global option に書く。ssh 先
の `sv pick` と status line はそれを読む。

## 飛び方

`sv pick` と `sv jump` は、呼んだ tmux の client の tty と pane を引数に取る (binding
が `#{client_tty}` と `#{pane_id}` を渡す)。

- **同じホストの pane**: `switch-client` でその session / window / pane に移る。
- **別のホストの pane**: (1) 呼んだ client の tty に WezTerm へのエスケープシーケンスを
  書き、WezTerm がそのホストのタブに切り替える。(2) そのホストの tmux で
  `switch-client` する。daemon のホストからは ssh で直接、ssh 先からは sv の inbox 経由
  で daemon が次の観測で行う (最大 `SV_POLL` 秒遅れる。60 秒より古いものは捨てる)。

## WezTerm のタブ切り替え

tmux は外側の端末の title を `<host_short>:<session>:<window>` にする
(`set-titles on` と `set-titles-string`)。WezTerm のタブの title はこれになり、どのタブ
がどのホストの tmux かが title の前方一致で分かる。

sv が書くシーケンスは `ESC ] 1337 ; SetUserVar=sv_focus=<base64> BEL` で、値は
`<host_short> <nonce>` (nonce は数字)。`wezterm.lua` は `user-var-changed` で値の最初の
語を host_short とし、今の workspace の window のタブのうち、pane の title が
`<host_short>:` で始まるものを `activate` する。呼んだ pane と同じ window のタブを優先
し、別の window ならその window も前に出す。呼んだ pane のタブが該当するときは何もせ
ず、見つからなければ toast で知らせる。別の workspace の window のタブは探さない
(`gui_window()` がエラーになる)。WezTerm 20230712 は同じ値が続いても毎回
`user-var-changed` を起こすので、nonce は無くても動く。

タブは title で探すので、ssh 先の tmux は WezTerm のタブから直接 attach する (`ssh <host>` のあと
`tmux attach`)。手元の tmux の中から ssh した先の tmux の title は手元の tmux の pane
に入り、WezTerm には届かない。

確かめたのは Windows の WezTerm (20230712) だけで、mac の WezTerm では確かめていない。
Windows では別の GUI プロセスに title の違うタブと window を作り、OSC を送って、
切り替え、window を前に出すこと、該当なし、呼んだタブ自身が該当する場合を確かめた。

## 反映

- tmux: `chezmoi apply` のあと、動いている tmux で `tmux source-file ~/.tmux.conf`。
  binding、title、hook、status line がその場で変わる。WezTerm のタブの title は
  `<host>:<session>:<window>` になる。
- WezTerm: macOS / NixOS は `chezmoi apply` で、Windows は WSL の `chezmoi apply` が
  `%USERPROFILE%\.wezterm.lua` にコピーする (`docs/wezterm.md`)。WezTerm は設定の変更を
  自分で読み直す。
- omp extension: `chezmoi apply` で `~/.omp/agent/extensions/` に入り、次に起動した omp
  から効く。
- sv: supervisor の repo の手順で入れる。ssh 先には `sv-inbox` が `~/.local/bin/sv` と
  して入る。

## 試験

`scripts/test-tmux-agent-attention.sh` が、別の tmux server (`tmux -L`) と偽の
`~/.local/bin/sv` で、title、`prefix + a` / `prefix + M-n` (sv が成功、失敗、無いとき)、
focus での `done` → `idle` (ほかの state は変えない、nvim の自動 zoom の hook も残る)、
`@sv_waiting` の表示を確かめる。`dot_tmux.conf` を変えると prek が走らせる。

`scripts/test-tmux-agent-state.sh` は、omp extension に omp のイベントを流し、別の tmux
server の pane に残る option を確かめる (各遷移、subagent と入れ子の omp が書かないこ
と、5 分ごとの打ち直し、hook の `idle` を上書きしないこと、tmux の起動に失敗した後の書
き直し、終わるときの unset)。extension を変えると prek が走らせる。
