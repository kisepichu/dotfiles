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
| 矢印キー | カーソルを 10 px 動かす (Neru の既定) |
| `Return` / `Shift+L` | 左クリック (`Return` は追加。vim モードも `Return` でクリックする) |
| `Shift+R` / `Shift+M` | 右 / 中クリック (Neru の既定) |
| `;` | ドラッグ&ドロップ。1 回目で左ボタンを押し、動かして 2 回目で離す。押したまま `Escape` で抜けても離れる |

この表はモードごとの既定に重ねる形で、hints、grid、recursive grid、bisect、scroll の
それぞれに同じものを書いている (既定をモードごとに持っているため)。

### ドラッグを `Shift+I` / `Shift+U` から `;` に変えた理由

既定の `Shift+I` (押す) / `Shift+U` (離す) でドラッグすると、Shift が押しっぱなしに
なることがある (Neru 1.64.0、Windows)。

- Neru は「Shift なしのドラッグ」にするため、`Shift+I` で左ボタンを押す前に、押されて
  いる Shift を OS 上でいったん離し、ドラッグの終わりに押し直す
  (`internal/adapter/platform/windows/modifiers.go` の `keepForRelease`)。
- その間にユーザーが Shift から指を離し、`Escape` などでモードを抜けてドラッグを
  終えると、押し直した Shift を離すものがなく、もう一度 Shift をタップするまで押された
  ままになる。
- `Shift+U` で終えたときは押しっぱなしにならないが、ドロップに Shift が付く
  (エクスプローラーでは、コピーでなく移動になる)。

修飾キーなしでドラッグを始めれば、Neru は何も離さないので押し直しも起きない。そこで
`action left_click --toggle` を `;` に割り当て、`Shift+I` / `Shift+U` は外した。`;` は
hints のラベル (`asdfghjkl`)、grid のキー、recursive grid のセル、bisect の分割、
scroll のキーのどれにも使われていない。この PC のキーボードは US 101 キー
(`LayerDriver JPN = kbd101.dll`) で、`;` は `L` の右。

移動は一時 `Shift+H/J/K/L` にしたが、矢印キーに戻した。Shift を押したままカーソルが
動くので、Shift+マウス移動で反応するもの (Yomitan のポップアップ辞書) が開く。修飾
キーなしの `h j k l` は、hints のラベル、grid のキー、recursive grid のセル
(`h j k`)、bisect の分割、scroll のスクロールとぶつかる。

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
