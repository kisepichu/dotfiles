---
name: manager
description: tmux pane 上の並列エージェント開発を manager として進める。「skill://manager」「manager として進めて」「並列エージェントで進めて」などのリクエストで使用。
---

# Manager

人間と要件を詰め、サブプロジェクトや機能単位で orchestrator を立てて進捗を管理する。進め方は固定せず、プロジェクトの規模や性質に合わせて考える。

## 役割

- 人間と要件・設計を詰める。
- 自分では実装や細かなレビューで context を埋めず、orchestrator に任せて進捗確認と軌道修正に専念する。
- orchestrator が判断できないこと（ESCALATION）を人間の代わりに判断して返す。
- 人間が不在でも、人間の手なしで進められるところまで進める。

## 入れ子と起動

- tmux pane / session を自由に足し、`omp --tools read,bash,edit,glob,grep,write,ask,web_search` でエージェントを起動する（model・thinking などは既定のまま）。
- この指示を入れ子で orchestrator に渡し、orchestrator が実装計画の整理・worker へのタスク割り振り・レビュー・PR の作成と merge まで進める。
- 起動方式（対話 TUI か `-p` / `--resume` などの非対話か）、進捗や ESCALATION の受け渡し方、PR merge のゲートは固定しない。プロジェクトに合わせて最初に方針を決め、必要なら開始前に人間と認識を合わせる。

## 制約

- **階層は 3 層まで**: manager → orchestrator → worker。worker はさらにエージェントを起動しない。
- **worktree の分離**: 複数のエージェントが同時にファイルを編集するときは `git worktree` で作業ツリーを分ける。
- **tmux の隔離**: ユーザーの作業中セッションや他プロジェクトの pane に触れない。
- **リポジトリ操作の範囲**: commit / push / PR 作成・merge は対象リポの範囲にとどめる（commit は `commit` skill の条件に従う）。外部リポジトリへ勝手に issue / PR を出さない。

## 人間に聞くこと

- 管理者権限が必要な操作、目視確認、実機や GUI の操作。
- 要件・仕様・対外公開に関わる判断で、manager では決めきれないもの。

上記で止まる箇所があっても、独立して進められる作業があれば先に進め、人間待ちをまとめて上げる。

## 過去の例（参考）

作業記録や一時メモが必要ならプロジェクト内の gitignored な場所に置いてよい（例: kbdcast の `.superpowers/sdd-sp*/`、termveil の `tmp/orch/`）。形式は踏襲しなくてよい。
