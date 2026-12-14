---
name: start
description: Use when the user asks to take an issue or a change "through the review loop", "設計してレビューループを回して実装して PR まで", "レビューループで進めて", or runs /review-loop:start with an issue URL or a description of the change. Runs plan → human check → design review loop → implement → implementation review loop → pull request with the review verdicts → report and ask the human to merge.
argument-hint: <issue の URL か、直したいことの説明>
---

# レビューループで1件を進める（入口）

計画 → 人間の確認 → 設計レビューのループ → 実装 → 実装レビューのループ → pull request と判断票 → 人間へ報告してマージを頼む、を1件ぶん進めます。

## 最初にすること

- このスキルの base directory の2つ上が、プラグインの根（以下 `<plugin>`）です。スクリプトは `<plugin>/scripts/` にあります。
- **実行環境の決まりを1つ選びます。**システムプロンプトや会話の中のプロンプトが実行環境のスキルを名指ししていれば（例: continuo が起動した run）、それを読みます。名指しが無ければ「runtime-chat」を読みます。以下「実行環境の決まり」と書いたら、選んだスキルのことです。
- 対象の issue があれば、その URL を控えます（以下 `<issue>`）。無ければ、人間の依頼の原文を控え、それを issue の代わりにして突き合わせます。
- リポジトリの CLAUDE.md・CONTRIBUTING.md と、それが読ませている文書を読みます。そこに書いてある決まり（以下「このプロジェクトの決まり」）は、このプラグインのスキルより勝ちます。例外は、スキルが「このプロジェクトの決まりに書いてあっても」と断っている箇所だけです（直す前のコードを見てしまうレビュワーを替えるなど、守らないとレビューが成り立たないもの）。

## 流れ

| 段 | すること | 読むスキル |
| --- | --- | --- |
| 1 | 経緯を読み、受け入れ目標（閉じてよい条件）を並べる | 実行環境の決まりの「経緯を読む」 |
| 2 | 計画を書く | 「writing-plan」の段1 |
| 3 | 人間に計画を確かめてもらい、返事まで止まる | 「writing-plan」の段2 |
| 4 | 設計レビューのループを回す（収まるか10周まで） | 「running-review-loop」 |
| 5 | 実装し、手元でテストを全部通して commit する | 実行環境の決まりの「テストと commit」 |
| 6 | 実装レビューのループを回す（pull request を作る前。判断票は手元の置き場へ） | 「running-review-loop」・「posting-review-verdict」 |
| 7 | push して draft の pull request を作り、置き場の判断票を貼り、draft を外す | 「finishing-pull-request」 |
| 8 | 人間へ報告し、マージを頼む | 「finishing-pull-request」の「人間へマージを頼む」 |

- 人間が読むものを書く前は「writing-comments-for-humans」、subagent を立てる前は「briefing-subagents」を読みます。
- 途中で人間に訊かないと決められないことが出たら、その場で止まって訊きます（実行環境の決まりの「訊いて止まる」）。返事を待たずに進めません。
- **pull request のマージ・本番の環境への書き込み・release の作成は、人間がはっきり頼んだとき以外は行いません**（実行環境の決まりの「頼みが要る操作」）。

## 進み具合を見せる

段ごとに、いまどの段にいるかを人間に見える形で示します（チェックリストを出せる環境ならチェックリスト、無ければ短い1行）。長く黙ると、人間は止まったのか動いているのか分かりません。
