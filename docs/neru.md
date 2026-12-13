# Neru (Windows)

Windows ホストでは [Neru](https://github.com/y3owk1n/neru) でマウスをキーボードから
動かす。クリックできる要素にラベルを出す hints と、画面を区切って絞り込む
grid 系のモードがある。Windows 版は Beta。

## 導入

winget、Scoop、Chocolatey には無い。公式のインストールスクリプトで入れる。

```powershell
irm https://raw.githubusercontent.com/y3owk1n/neru/main/scripts/install.ps1 | iex
```

- 管理者権限は要らない。`%LOCALAPPDATA%\Programs\neru\neru.exe` に入り、ユーザーの
  PATH、スタートメニューの `Neru`、PowerShell の profile への補完を足す。
- 最後にログオン時の自動起動を聞かれる。あとから `neru services install` でも登録
  できる (下記「起動」)。
- もう一度実行すると更新される。`-Uninstall` で消せる (フラグを付けるときは
  `& ([scriptblock]::Create((irm …))) -Uninstall` の形にする)。

## 配置

設定は `dot_config/neru/config.toml` にある。Neru は Windows ホストでしか動かさない
ので、chezmoi はどの環境でも `~/.config/neru/` を無視する (`.chezmoiignore`)。
WSL で `chezmoi apply` すると、`run_onchange_after_42-install-windows-neru-config.sh.tmpl`
がこのファイルを `%APPDATA%\neru\config.toml` にコピーし、Neru が動いていれば
`neru config validate` で確かめてから `neru config reload` で読み込ませる。

- Windows 側のコピーを直接編集しても、次のコピーで上書きされる。変更は repo 側で
  行う。最初のコピーの前に手書きの設定があれば `config.toml.pre-dotfiles` に退避する。
- `neru config set` は同じフォルダの `config.override.toml` に書き、こちらが
  `config.toml` より優先される。スクリプトはこのファイルがあると警告する。
- 設定に書くのは既定値から変えたものだけ。書いていない項目は既定値のまま。

## キー

| キー | モード |
|---|---|
| `Ctrl+Alt+Space` | hints。ラベルを打つとそこをクリックして終わる (Vimium の `f` と同じ) |
| `Ctrl+Alt+C` | recursive grid。6×3 のセルを選んで絞り込む。上の行から `e r t y u i` / `d f g h j k` / `c v b n m ,`。`Space` で最初から、`Backspace` で 1 つ戻る |
| `Ctrl+Alt+G` | grid。行と列のラベルを打ってセルへ飛ぶ |
| `Ctrl+Alt+D` | bisect。`h j k l` で半分、`y u b n` で 4 分の 1 を残す |
| `Ctrl+Alt+S` | scroll。`j`/`k`、`u`/`d`、`gg`/`G`、`h`/`l` |
| `Ctrl+Alt+M` | monitor select。もう一方のディスプレイにカーソルを移す |

どのモードでも `Escape` で抜ける。monitor select 以外のモードでは、最後の操作に次の
キーを使う。

| キー | 動作 |
|---|---|
| `Shift+H` / `Shift+J` / `Shift+K` / `Shift+L` | カーソルを左 / 下 / 上 / 右へ 10 px 動かす |
| `Return` | 左クリック |
| `Shift+R` / `Shift+M` | 右 / 中クリック |
| `Shift+I` → `Shift+U` | ドラッグ&ドロップ (`Shift+I` で左ボタンを押し、動かして `Shift+U` で離す) |

Neru の既定では移動が矢印キー、左クリックが `Shift+L` だが、移動を `Shift+H/J/K/L` に
変えたので `Shift+L` とぶつかり、左クリックを `Return` に移した (vim モードも
`Return` でクリックする)。矢印キーは外した。小文字の `h j k l` はそのまま、hints の
ラベル、grid のキー、bisect の分割、scroll のスクロールに使われる。この既定は
hints、grid、recursive grid、bisect、scroll がそれぞれ持っているので、設定ではモード
ごとに同じ表を書いている。

### 既定のキーから変えた理由

既定は `Ctrl+Shift+Space` (hints)、`Ctrl+Shift+C/G/B/S` だが、どれもほかのアプリと
ぶつかる。

- WezTerm: `Ctrl+Shift+C` がコピー、`Ctrl+Shift+Space` が QuickSelect。
- Brave: `Ctrl+Shift+C` が DevTools、`Ctrl+Shift+B` がブックマークバー。
- `Win+…` は GlazeWM と Windows が使う (`docs/window-manager-windows.md`)。

そこで修飾キーを `Ctrl+Alt` にし、文字は既定のままにした (Neru の Getting started
の例と同じ)。ただし `Ctrl+Alt+B` はこの PC のほかのプログラムが
`RegisterHotKey` で取っていた (どのプログラムかは調べていない) ので、bisect は
`Ctrl+Alt+D` にした。Neru はモードを新しいキーに割り当てると、そのモードの既定の
キーを外す。

ほかのプログラムが取っているキーは Neru が登録できず、押してもそのプログラムに
届く。キーを変えたら一度押して確かめる。

## 起動

ログオン時に、タスクスケジューラのタスク `\Neru` が `neru.exe launch` を起動する。
登録は一度だけ行う。

```
neru services install
```

- 登録と同時に起動する。手で起動した Neru が動いているときは、先にトレイアイコンの
  メニューから終了する (二重に起動しないように)。
- タスクはログオンしたユーザーのセッションで、通常の権限 (`LeastPrivilege`) で動く。
  実行時間の上限は無く、失敗すると 1 分おきに 3 回まで起動し直す。
- `neru services status` で登録と動作の状態を見る。`neru services restart` で起動し
  直す。`neru services stop` は止めたうえでタスクを無効にするので、次のログオンでも
  起動しない。戻すときは `neru services start`。登録を消すのは
  `neru services uninstall`。
- インストールスクリプトで更新すると、タスクをいったん外し、新しい `neru.exe` で登録
  し直す。
- WSL から `powershell.exe` 経由で起動した Neru は、クラッシュの記録が無いまま止まって
  いたことが 2 回あった。手で起動するときもスタートメニューの `Neru` を使う。

`neru status` で動いているか、`neru doctor` で各機能の状態を確かめる。

## 注意点

- 管理者権限で動いているアプリが前面にあると、ホットキーとカーソル移動は効くが、
  モードはキーを受け取れず、クリックやスクロールは捨てられる (Neru の既知の制限)。
- WezTerm の画面の中身は UI Automation に出てこないので、hints はメニューに 1 つ
  出るだけ。端末の中は recursive grid か WezTerm の QuickSelect を使う。
- Neru のオーバーレイ (`neru-overlay`) は GlazeWM に管理されない
  (`glazewm query windows` に出てこない) ので、GlazeWM 側のルールは要らない。
