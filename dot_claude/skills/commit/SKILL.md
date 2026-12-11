---
name: commit
description: コミットを行う。「コミットして」「コミット」などのリクエストで使用。
allowed-tools: Read, Grep, Glob, Bash(git agent-guard), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git add:*), Bash(git apply --cached:*), Bash(git commit:*), Bash(git push:*), Bash(git stash:*), Bash(pnpm:*), Bash(cargo:*)
---

# コミットスキル

## 手順

1. `git status` と `git diff` でステージ済み・未ステージの変更を確認する
2. `git log` で直近のコミットメッセージのスタイルを確認する
3. 変更内容からコミットメッセージを考える。「なぜ」を中心に、1〜2 文で簡潔にする
4. `git add <ファイル...>` でファイルをステージする。`git add -A` や `git add .` は使わず具体的なファイル名を指定する。ファイル内の一部の変更だけをステージする場合は、対象 hunk だけを含むパッチを `/tmp` に書いて `git apply --cached --recount <パッチ>` で適用する
5. `git agent-guard` を単独で実行し、commit の使用可否を確認する
   - `allowed (...)`（終了コード 0）: 使用可。手順 6 へ進む。
   - `denied (...)`（終了コード 1）: 使用禁止。

   判定はそのリポの `.git/config` だけを見る。`agent.allowCommit` が `true` なら可、`false` なら不可、未設定なら origin の owner（ホスト直後のパス先頭）が `kisepichu` のときだけ可。使用禁止は業務プロジェクトなど、個人リポと確認できないリポジトリであり、**エージェントがコミット・プッシュしてはいけない**。ステージした内容・コミットメッセージ案・判定理由をユーザーに伝え、ここでスキルを終了する。`git agent-guard` を実行できなかった場合も同じ。`agent.allowCommit` の変更は提案しない。
6. `AGENTS.md` や `CLAUDE.md` にコミット前チェックの指定があれば必ず実行する。その他のチェック系コマンド（lint・test など）も実行し、失敗したら修正して再実行する
7. hook や formatter がファイルを変更した場合は、差分を確認してから該当ファイルだけ再度 `git add` する
8. `git commit --no-gpg-sign -m "<コミットメッセージ>"` でコミットする
9. 必要なら `git push` でプッシュする

## 注意事項

- コミットメッセージはプロジェクトの慣例に合わせる。
- チェックがすべて通るまでコミットしない。
- ユーザーが GPG 署名を明示した場合だけ、passphrase 入力のための `/tmp/commit_<timestamp>.sh` を生成してユーザーに実行してもらう。
- 使用禁止のリポでは、Git 2.54 以上のグローバル hook が同じ判定で commit・merge・rebase・cherry-pick・revert・push を `git-agent-guard:` のエラーで止める。`--no-verify` や設定の変更で回避せず、ユーザーに引き継ぐ。
