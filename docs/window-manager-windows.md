# ウィンドウマネージャ (Windows / GlazeWM)

Windows ホストでは [GlazeWM](https://github.com/glzr-io/glazewm) で
`docs/superpowers/specs/2026-11-21-window-manager-design.md` のキー配置を使う。
`Mod` は `Win`。

## 配置

設定は `dot_glzr/glazewm/` にある。chezmoi は Windows ネイティブ以外ではこの
ディレクトリを無視する (`.chezmoiignore`)。WSL で `chezmoi apply` すると、
`run_onchange_after_36-install-windows-glazewm-config.sh.tmpl` が次の 5 ファイルを
`%USERPROFILE%\.glzr\glazewm\` にコピーする。5 ファイルのどれかが変わったときだけ
再実行される。GlazeWM が動いていれば、`config.yaml` が変わったときは設定を再読み込み
させ、`win-key-mask.ahk` が変わったときは GlazeWM の `shell-exec` で起動し直す
(`#SingleInstance Force` で古いものと入れ替わる)。再読み込みはすべての窓に
`window_rules` をやり直し、窓が直前のワークスペースへ移ることがあるので
(下記「GlazeWM 3.10.1 の注意点」)、`config.yaml` が変わらないときはしない。

- `config.yaml`: GlazeWM の設定
- `window-picker.ahk`: `Win+Space` のウィンドウピッカー (AutoHotkey v2)
- `window-picker-lib.ahk`: ピッカーの JSON 解析と絞り込み。テストは
  `scripts/test-glazewm-window-picker.sh` (prek のフックとして実行される)
- `win-key-mask.ahk`: `Win` を使った操作のあとに Start メニューが開くのを防ぎ、
  `Win+数字` を押し続けたときのキーリピートを捨てる (下記「Win キーと Start
  メニュー」「キーの長押し」)。GlazeWM の `startup_commands` で起動し、GlazeWM が
  終了すると自分も終了する
- `display-off.ps1`: 画面を消し、実機のキーかマウスを操作するまで消したままにする
  (下記「ワークスペースとディスプレイ」)。スクリプトはデスクトップに
  ショートカット `display off` を作り、このファイルを指すようにする

Windows 側のコピーを直接編集しても、次のコピーで上書きされる。変更は repo 側で
行う。ワークスペースとディスプレイの割り当ては再読み込みだけでは組み直されない
ので、`workspaces` を変えたときは GlazeWM を再起動する (下記「終了と再起動」)。
再起動すると `startup_commands` で Brave と WezTerm の窓がもう 1 つずつ開く。

## 初回セットアップ

一度だけ行う。スクリプトは、手順 1〜3 が済んでいないと警告とコマンドを表示する。

1. GlazeWM を入れる。Zebar は入れない。UAC の確認が 1 回出る。

   ```
   winget install --id glzr-io.glazewm --exact --override "/quiet /norestart Custom_InstallZebar=0"
   ```

2. AutoHotkey v2 を入れる。

   ```
   winget install --id AutoHotkey.AutoHotkey --exact
   ```

3. `Win+L` を GlazeWM に渡すため、画面ロックを無効にする。管理者のターミナルで
   実行する。WSL から起動したプロセスは中整合性レベルで動き、`Policies` キーには
   読み取り権限しかないので、スクリプトからは書けない。

   ```
   reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\System" /v DisableLockWorkstation /t REG_DWORD /d 1 /f
   ```

   `Win+L` だけでなく Ctrl+Alt+Del 画面の「ロック」も使えなくなる。
4. WSL で `chezmoi apply` する。
5. GlazeWM のトレイアイコンを右クリックし、「Run on system startup」にチェックを
   入れる。
6. ほかのタイル型ウィンドウマネージャと窓の自動配置を止める。PowerToys の
   FancyZones は無効にする。komorebi などがスタートアップに登録されていれば外す。

## キー

| キー | 動作 |
|---|---|
| `Win+1`〜`9` | ワークスペース N へ移動。表示中の番号をもう一度押すと直前のワークスペースに戻る |
| `Win+0` | 縦置きディスプレイのワークスペース 0 へ移動 (Windows だけ) |
| `Win+Shift+1`〜`9`, `Win+Shift+0` | 窓をワークスペース N へ送り、一緒に移動する |
| `Win+H/J/K/L` | 左/下/上/右の窓へフォーカス |
| `Win+Shift+H/J/K/L` | 窓を左/下/上/右へ動かす |
| `Win+F` | 全画面の切り替え |
| `Win+Shift+Space` | フローティングの切り替え |
| `Win+-` / `Win+=` | 幅を 5% 狭く / 広く |
| `Win+Space` | ウィンドウピッカー |
| `Win+Shift+F` | termveil Hint Overlay の表示 / 閉じる (導入時のみ) |
| `Win+Shift+Esc` | termveil の全 Reveal を即時解除 (導入時のみ) |
| `Win+Shift+B` | OBS の Browser ぼかしフィルタをトグル (導入時のみ) |

GlazeWM が使う `Win+…` は、同じキーの Windows 標準の動作 (タスクバーの
`Win+数字`、拡大鏡の `Win+-`/`Win+=`、音声入力の `Win+H` など) より優先される。

入力言語 (ENG / JPN) の切り替えは `Win+Space` から **`Win+Ctrl+Space`** に移す。
GlazeWM はバインドにない修飾キー (ここでは Ctrl) が一緒に押されているとキーを
素通しするので、`Win+Ctrl+Space` は Windows に届く。左 `Alt+Shift` でも切り替え
られる。

### Win キーと Start メニュー

Windows は、`Win` を押してから離すまでにほかのキーが届かないと Start メニューを
開く。GlazeWM は `Win+2` の `2` のように、バインドしたキーを Windows に渡さない
ので、短く押すと Start が開くことがある
([glazewm#1215](https://github.com/glzr-io/glazewm/issues/1215))。最初の確認では
再現しなかったが、使っているうちに `Win+数字` と `Win+Space` のあとに Start が
開くようになった。`Win+Space` では Start にフォーカスを取られてピッカーを操作
できなくなった。

そのため `win-key-mask.ahk` が、`Win` を押した瞬間に未割り当てのキー (`vkE8`) を
送る (`~LWin::SendEvent("{Blind}{vkE8}")`)。Windows からは毎回「`Win` を使う組み合わせ
だった」と見えるので、Start は開かない。副作用として `Win` を単独で押しても Start
は開かない。Start は `Ctrl+Esc` かタスクバーの Start ボタンで開く。

`Send` ではなく `SendEvent` を使う。AutoHotkey v2 の `Send` は SendInput モードで、
送る間だけキーボードフックを外し、送ったあとに付け直す。外す依頼にフックの
スレッドが 500 ms 以内に応じないと、AutoHotkey はまだ付いているとみなして
付け直しを飛ばし、遅れて届いた外す依頼でフックが消える。VRChat などで Windows
全体が重いときにこれが起き、スクリプトを再起動するまで `Win` 単独で Start が
開いた (KeyHistory で `Keybd hook: no`)。`SendEvent` はフックを外さない。

ピッカーは、ほかの窓 (Start を含む) にフォーカスが移ると 0.25 秒以内に閉じる。

### キーの長押し

GlazeWM 3.10.1 は、キーリピートで届く押下でもバインドを実行する。`Win+2` を
0.5 秒以上押し続けると `focus --workspace 2` が毎秒約 30 回届き、
`toggle_workspace_on_refocus` によって 2 と直前のワークスペースを往復して画面が
点滅する。GlazeWM はキーの入力を上限なくためて 1 件ずつ処理するので、切り替えが
追いつかないと、キーを離したあとも往復が続き、その間に押したキーも後回しになる。

`win-key-mask.ahk` は、`Win+0`〜`9` と `Win+Shift+0`〜`9` を 1 回押すごとに
1 回だけ GlazeWM に渡す。GlazeWM がキーボードフックを入れたあとで
`startup_commands` から起動するので、キーは `win-key-mask.ahk` が先に受け取る。
数字キーを止め、同じ押下を `SendEvent` で GlazeWM に送り直し、数字キーを離す
まで (`KeyWait`) リピートを捨てる。

`Win+H/J/K/L`、`Win+Shift+H/J/K/L`、`Win+-`/`Win+=` は押し続けて繰り返せるよう、
対象にしていない。`Win+F` と `Win+Shift+Space` も押し続けると切り替えを繰り返す
が、対象にしていない。

## ワークスペースとディスプレイ

GlazeWM はディスプレイに左から 0, 1, … と番号を付ける。この PC では左の縦置きが
0、メインが 1 になる。

- ワークスペース 1〜9 はメインに固定する (`bind_to_monitor: 1`)。
- ワークスペース 0 は縦置きに固定する (`bind_to_monitor: 0`)。`Win+0` で移動し、
  `Win+Shift+0` で窓を送る。
- ディスプレイが 1 枚のときは割り当てが無視され、すべてそのディスプレイに開く。
  ディスプレイの並びを変えたら番号を見直す。

画面の電源を切ると、モニターによっては Windows から「取り外された」ように見える。
GlazeWM はそのディスプレイのワークスペースを残ったディスプレイへ移し、電源が
戻ると固定先のワークスペースを元のディスプレイへ戻す。固定 (`bind_to_monitor`)
が無いと戻らない。また、空いているワークスペースの定義が無いと
`No workspace config available to activate workspace` になる。

GlazeWM はフォーカスを移すたびに合成のマウス入力 (`SendInput`) を送る。どれかの
窓が開くか閉じるだけでフォーカスは移るので、画面を消している間でもこの入力で
画面がつく。`display-off.ps1` は Raw Input で実機からの入力 (`hDevice` が NULL で
ない入力) を見分け、それが来るまでは画面がつくたびに 0.25 秒後に消し直す。
10 秒間に 5 回ついたときは、実機の入力を見分けられていないとみなして終了する
(リモートデスクトップからの操作など)。ただし GlazeWM 自身の入力 (`dwExtraInfo`
が 6379) の直後についた分は数えない。Unity のスクリプト再読み込みのように窓を
次々に開閉するアプリがあると、GlazeWM のフォーカス移動だけで 10 秒間に 5 回を
超え、終了して画面がついたままになるため。

実機からの入力でも、終了するのはキーを押したとき、マウスのボタンかホイールを
使ったとき、マウスを 1 秒以内に生のカウントで 100 (800 DPI で約 3 mm) 以上
動かしたときだけ。机の振動などで数カウントだけ動いた入力でも画面はつくが、
それで終了すると消し直す者がいなくなり、朝まで画面がついたままになる。この
ような入力では終了せず、ほかの入力と同じく消し直す。

## アプリの固定 (slot)

| slot | アプリ | ルール (`window_rules`) |
|---|---|---|
| 1 | ゲーム (VRChat, Overwatch, Street Fighter 6) | `move --workspace 1`, `set-fullscreen` |
| 2 | Brave | `move --workspace 2` |
| 3 | WezTerm | `set-tiling`, `move --workspace 3` |
| 4〜9 | 空き。そのとき開いた窓を置く | なし |

- ルールは窓ごとに一度だけ動く。あとは `Win+Shift+N` で自由に動かせる。
- Brave の PWA (Discord のショートカットなど) も `brave.exe` なので slot 2 に入る。
- WezTerm は `window_decorations = "RESIZE"` のせいで GlazeWM から「サイズを変え
  られない窓」に見え、そのままだとフローティングになる。`set-tiling` でタイル
  表示に戻している。
- ゲームはボーダーレスウィンドウで動かし、GlazeWM の管理下で全画面にする。
  `ignore` にするとワークスペースの木から外れ、`Win+1` が空のワークスペースを
  開くことになる。
- Windows のライブキャプション (`LiveCaptions`) は `set-floating --shown-on-top` で
  最前面のフローティングにし、slot 1 の全画面のゲームの上に出す。
  `--shown-on-top` が無いと GlazeWM は再描画のたびに `HWND_NOTOPMOST` を付け、
  フォーカスしたゲームの下に隠れる。

### ゲームを足す

1. ゲームを起動し、WSL で実行ファイル名を調べる。

   ```bash
   '/mnt/c/Program Files/glzr.io/GlazeWM/cli/glazewm.exe' query windows | jq -r '.data.windows[] | "\(.processName)\t\(.title)"'
   ```

   タスクマネージャーの「詳細」タブに出る名前から `.exe` を除いたものでもよい。
2. `dot_glzr/glazewm/config.yaml` の slot 1 のルールに 1 行足す。

   ```yaml
         - window_process: { equals: 'NewGame' }
   ```

3. `chezmoi apply` する。すでに開いている窓にはルールが効かないので、ゲームを
   起動し直す。

## ウィンドウピッカー (`Win+Space`)

すべてのワークスペースの窓を一覧にして、選んだ窓とそのワークスペースを表示する。

- 入力すると絞り込む。空白で区切った語がすべて「ワークスペース番号 アプリ名
  タイトル」に順番どおり含まれる窓が残る (飛び飛びでもよい)。連続して一致する
  窓ほど上に出る。
- `↑` / `↓` で選び、`Enter` かダブルクリックで移動する。`Esc` を押すか、ほかの
  窓をクリックすると閉じる。
- ブラウザのタブは窓ではないので、ブラウザのタブ検索を使う。

PowerToys Command Palette の「Switch windows」は使えない。GlazeWM は隠した
ワークスペースの窓を cloak する (`DWMWA_CLOAKED = 2`)。Command Palette の Window
Walker は、別の仮想デスクトップにある窓を除き、cloak された窓を一覧から外す
(`OpenWindows.cs`)。そのため、`glazewm query workspaces` の結果を AutoHotkey の
GUI に並べ、選んだ窓に `glazewm command focus --container-id <id>` を実行している。
GlazeWM 3.10.1 のこのコマンドはフォーカスを移すだけで、隠れたワークスペースを
表示し直さない (窓は cloak されたまま、画面も切り替わらない)。そのため、窓の
ワークスペースが隠れているときは先に `focus --workspace N` で表示する。表示中の
ワークスペースには送らない。`toggle_workspace_on_refocus` で直前のワークスペースに
戻ってしまうため。最小化された窓もこのコマンドでは戻らず、ワークスペースに移っても
何も見えない。そのため一覧を作るときに窓の状態 (`state.type`) も拾い、最小化されて
いれば `glazewm command --id <id> toggle-minimized` で元に戻してからフォーカスする。
どのコマンドをどの順に送るかは `window-picker-lib.ahk` の `PickerFocusCommands` が
決め、テストで確かめている。

## 終了と再起動

`glazewm.exe` は manifest で `uiAccess="true"` を指定しているので、通常の権限の
シェル (WSL を含む) からは `taskkill` できない。

- 終了: トレイアイコンの Exit、または WSL から
  `'/mnt/c/Program Files/glzr.io/GlazeWM/cli/glazewm.exe' command wm-exit`。
  隠れたワークスペースの窓を表示に戻してから終わる。
- 起動: スタートメニューの GlazeWM、または WSL から
  `cmd.exe /c start "" "C:\Program Files\glzr.io\GlazeWM\glazewm.exe"`。
- インストーラの最後に自動で起動したものも同じく通常の権限からは止められない。

### 応答しなくなったとき

キーにも `glazewm` の CLI にも反応しない (CLI は GlazeWM を待ち続けて戻らない)
ときは、管理者のターミナルで GlazeWM と見張り役の `glazewm-watcher` をまとめて
終了させる。

```
taskkill /F /IM glazewm.exe /IM glazewm-watcher.exe
```

`glazewm-watcher` が残ると GlazeWM の IPC ポート (127.0.0.1:6123) を握ったままに
なり、次の起動が `Only one usage of each socket address` (os error 10048) で失敗
する。

強制終了すると、隠れたワークスペースにあった窓が cloak されたまま見えなくなる
ことがある。GlazeWM を起動し直しても、cloak された窓は「見えない窓」として扱われ
拾われない。タスクマネージャーでそのアプリを終了して開き直すか、サインインし
直すと戻る。

### スリープ復帰後にキーが効かないとき

スリープから復帰したあと、`Ctrl` が押されたままの扱いになり、数字が入らない、
`f` `l` で tmux のペインが動く、ということが一度あった。OS のキー状態
(`GetAsyncKeyState`) では離されていたので、キーを自前で追跡しているソフト
(WezTerm、PowerToys Keyboard Manager、AutoHotkey、GlazeWM のどれか) が離した
イベントを取りこぼしていた。GlazeWM を入れる前から起きていたかは分からない。

左右の `Ctrl` (と `Shift`、`Alt`) を一度ずつ押して離す。WSL から AutoHotkey で
`Send("{LCtrl up}{RCtrl up}{LShift up}{RShift up}{LAlt up}{RAlt up}")` を実行して
も戻る (このときはこれで戻した)。

## GlazeWM 3.10.1 の注意点

- キーリピートでもバインドが動く (上記「キーの長押し」)。
- `toggle_workspace_on_refocus` が `move --workspace N` にも効く
  ([glazewm#1397](https://github.com/glzr-io/glazewm/issues/1397))。窓がすでに
  N にあると、直前のワークスペースへ移る。設定の再読み込みはすべての窓に
  `window_rules` をやり直すので、ワークスペース 2 の Brave などが直前の
  ワークスペースへ移る。ルールの行き先のワークスペースを表示しているときに
  新しい窓を開いたときも同じ。
- `shell-exec` のプログラムのパスを `"` で囲むと失敗する
  (`command doesn't have an ending "`)。パスは囲まずに書く。スペースを含んでいても、
  GlazeWM が単語を 1 つずつ足しながら実在するファイルを探す。引数は囲んでよい。
- tmux の `C-f M-1`〜`M-5` (レイアウト切り替え) は、WezTerm が `Alt+数字` を
  タブ切り替えに使うので届かない。`C-f Space` を使う。
