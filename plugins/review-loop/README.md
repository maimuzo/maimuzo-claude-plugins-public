# review-loop

1件の変更を、次の順に進める Claude Code のプラグインです。

1. 計画を書き、人間に確かめてもらう
2. 設計レビューのループを回す（2つの役のレビュワーを並列に走らせ、収まるか10周まで）
3. 実装し、手元でテストを全部通して commit する
4. 実装レビューのループを回す（pull request を作る前。判断票は手元の置き場へ）
5. draft の pull request を作り、判断票を貼り、draft を外す
6. 人間へ報告し、マージを頼む（マージは人間がする）

「収まっている」とは、その周の CRITICAL と HIGH が0件で、issue に無いものを削っていないことです。
周ごとの判断票（指摘ごとに直すか・直さないかと理由）は、issue か pull request のコメントへ書き足していきます。コメントの文字数の上限に近づいたときと、実装の判断票で、前の判断票が別のアカウント（同じリポジトリの OWNER / MEMBER / COLLABORATOR）のものだったときは、件数の遷移表を写して新しい1件にします。計画の判断票は、自分のアカウントのものだけを続きとして数えます。

## 入れ方

```
/plugin marketplace add maimuzo/maimuzo-claude-plugins-public
/plugin install review-loop@maimuzo-public
```

### claude.ai のプロジェクト・クラウドのセッションで使う

クラウドのセッションは、手元の `~/.claude/settings.json` も、リポジトリの `.claude/settings.json` の `extraKnownMarketplaces` も読みません（[What carries over from your setup](https://code.claude.com/docs/en/cloud-environments#what-carries-over-from-your-setup)）。
claude.ai のアカウントへ足します（[Install a plugin の Cloud session](https://code.claude.com/docs/en/plugins/install#install-a-plugin)）。

1. [claude.ai/customize/plugins](https://claude.ai/customize/plugins) で、マーケットプレイスとして GitHub の `maimuzo/maimuzo-claude-plugins-public` を足す
2. `review-loop` を有効にする
3. 新しいセッション（スレッド）を始める

アカウントへ足したプラグインは、サインインしているターミナルの Claude Code にも `review-loop@synced` として届きます。

### リポジトリの協力者に揃えて使ってもらう（ターミナル）

使うリポジトリの `.claude/settings.json` に書いて commit すると、そのフォルダを信頼した人の Claude Code がマーケットプレイスを登録します（[Require plugins per repository](https://code.claude.com/docs/en/plugins/org#require-plugins-per-repository)）。インストールは各自が1回行います（`claude plugin install review-loop@maimuzo-public --scope project`）。

```json
{
  "extraKnownMarketplaces": {
    "maimuzo-public": {
      "source": { "source": "github", "repo": "maimuzo/maimuzo-claude-plugins-public" }
    }
  },
  "enabledPlugins": {
    "review-loop@maimuzo-public": true
  }
}
```

## 使い方

```
/review-loop:start https://github.com/octocat/hello-world/issues/1
/review-loop:start 設定ファイルの読み込みで、空のファイルを渡すと落ちるのを直したい
```

## 中身

| スキル | 何をするか |
| --- | --- |
| `start` | 入口。流れと、段ごとに読むスキル |
| `writing-plan` | そもそも対応するかの3つの問い・計画に書くこと・人間の確認 |
| `running-review-loop` | 重さの4段・収まりの定義・毎周やること・2つの役（差分を読む役／関連処理まで見る役）・直す前に書くこと・何周回すか |
| `posting-review-verdict` | 判断票の形と、`scripts/verdict.sh` での探し方・書き足し方・手元の置き場からの貼り方 |
| `finishing-pull-request` | draft の pull request を作る・判断票を貼る・draft を外す・人間へマージを頼む |
| `writing-comments-for-humans` | 人間が読むものの書き方（受け入れ目標の節・8つの見出し・`報告:`/`質問:`/`依頼:`） |
| `briefing-subagents` | subagent へ渡すもの・渡さないもの |
| `runtime-chat` | 実行環境の決まり（チャットで訊いて止まる・`gh api` で経緯を読む・信じてよい指示・頼みが要る操作など） |

### 実行環境の決まり

環境によって違う8つの事柄（訊いて止まる・報告する・経緯を読む・信じてよい指示・テストと commit・向け先の branch・頼みが要る操作・AI の印）は、`runtime-chat` に預けてあります。
別の環境（常駐プロセスが Claude Code を起動して issue を回すなど）から使うときは、同じ8つの見出しを持つスキルを用意し、システムプロンプトで名指しします。

### GitHub への触り方

スキルとスクリプトは、GitHub へ `gh api`（REST）だけで触ります。`gh pr` / `gh issue` / GraphQL を通さない環境（claude.ai のクラウドのセッションなど）でも動かすためです。draft を外す操作だけは REST の口が無いので、`gh pr ready` が使えない環境では人間に「Ready for review」を押してもらいます。

### 判断票の印

| 判断票 | 1行目 | 2行目 |
| --- | --- | --- |
| 計画 | `<!-- review-loop:agent -->` | `<!-- design-review-result -->` |
| 実装 | `<!-- code-review-result -->` | `<!-- review-loop:agent -->` |

CI で `code-review-result`（実装の判断票の1行目）と `design-review-result`（計画の判断票の2行目。1行目の AI の印の直後）を数えれば、レビューを通していない pull request をマージできないようにできます。AI の印は実行環境のスキル（runtime-chat など）の「AI の印」の表が決め、リポジトリの CLAUDE.md などの決まりが印を決めていれば、そちらが勝ちます。スキルの手順は、その値を環境変数 `REVIEW_LOOP_AGENT_MARK` に入れて `verdict.sh` を叩きます。

## 必要なもの

- `gh`（GitHub CLI。`gh auth login` 済み）
- `git`・`awk`・`sed`・`mktemp`・`expr`・`cmp`（`scripts/verdict.sh` は POSIX の `sh` で動きます。jq は `gh` に入っているものを使います）
