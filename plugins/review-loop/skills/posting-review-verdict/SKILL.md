---
name: posting-review-verdict
description: review-loop で、設計レビューと実装レビューの判断票を探す前・貼る前（レビューループの毎周の段0 と段5）と、手元の置き場の判断票を pull request か issue へ貼る前と、貼ったあとに検査を回し直す前に読む。判断票の形・2行の印・スクリプトの叩き方・検査の回し直し方。
user-invocable: false
---

判断票の本文の先頭には、2行の印をこの順で置きます。計画は `<AI の印>` → `<!-- design-review-result -->`、実装は `<!-- code-review-result -->` → `<AI の印>`。`<AI の印>` は実行環境の決まりの「AI の印」です。スクリプトは環境変数 `REVIEW_LOOP_AGENT_MARK` で受け取るので、下の囲みはどれも、叩く行の頭でその値を渡します（`REVIEW_LOOP_AGENT_MARK='<AI の印>' sh …`）。**この1つを落とすと、実行環境の印ではなく既定の `<!-- review-loop:agent -->` で書き・探します。**
周ごとに新しいコメントを足さず、前の周の判断票へ書き足します。探すのは段0 の `verdict.sh find`、貼るのは段5 の `verdict.sh post` で、段5 は1つの周で1回だけ叩きます。
判断票をエディタやツールの Edit で直接書き換えません。

`<plugin>` はこのプラグインの根です（このスキルの base directory の2つ上）。スクリプトは `<plugin>/scripts/verdict.sh` で、GitHub へは `gh api`（REST）だけで触ります。

## 判断票の貼り方

人間が判断票で見るのは、貼ってあるかと、周ごとの件数の移り変わりです。だから件数の遷移表を必ず付け、周ごとの中身は `<details>` で畳みます。

### 貼る先

| 判断票 | ふだんの貼る先 | 貼る先がまだ無いとき |
| --- | --- | --- |
| 計画（`KIND=計画`） | issue のコメント（`ISSUE=<番号>`） | issue が無い作業では、手元の置き場（`TO=手元`）。pull request を作ったら、その pull request へ貼る |
| 実装（`KIND=実装`） | pull request のコメント（`PR=<番号>`） | pull request を作る前は、手元の置き場（`TO=手元`）。作ったら貼る |

手元の置き場は、git の管理ディレクトリの中（`$(git rev-parse --absolute-git-dir)/review-loop-verdicts/plan/` と `…/impl/`）です。commit に混ざりません。branch ごとには分けません（計画のレビューを回してから作業の branch を切っても、判断票を見失わないため）。代わりに、最初の1件を書いたときの branch を控えておき、別の branch で段0 を叩くと、それを知らせる1文が付きます。公開のコメントにこのパスを書きません。

`REPO=` は貼る先（あとで貼る先）のリポジトリ（`owner/repo`）です。

### 貼り上がりの形

```markdown
<!-- review-loop:agent -->
<!-- design-review-result -->
# レビューの判断票（計画）

| 周 | CRITICAL | HIGH | MEDIUM | LOW |
| --- | --- | --- | --- | --- |
| 1周目 | 0 | 1 | 0 | 1 |
| 2周目 | 0 | 0 | 1 | 0 |

- 2周目で削除: <削った内容を1行で>

<details>
<summary>1周目</summary>

## 報告: この issue の受け入れ目標と、いまの作業と、残り

- 受け入れ目標:
  1. <閉じてよい条件>
- いまの作業: <この周でしたこと>（受け入れ目標の 1 に寄与）
- 残りの作業（この順で進める）:
  1. <手順>（AI の番 / 人間の番）
- 人間が次にすること: <無ければ「ありません（AI が進めます）」>

## 報告: <一言で中身が想像できる節の題名>

> （その節が答えている原文だけを引く）

### 何が言いたいのか

### 三行まとめ

### 前提

### 単語の説明

### 既存の構造がどうなっているか

### 何が問題なのか

### 詳細

| 指摘 | 重さ | 中身 | 直すか | 理由 | 数えた結果 | 分類 |
| --- | --- | --- | --- | --- | --- | --- |
| 片付けの順序 | HIGH | worktree を消す前に branch を消している | 直す | branch を出している worktree が在ると、branch は消えない。順序を入れ替えないと、片付けが毎回途中で止まる | `git worktree remove` を `~/src/myproj` で2件 | 前の周に既に在った |
| 変数名の揺れ | LOW | repoDir と repoPath が混在 | 直さない | レビュワーは同じ値の名前の揺れと見たが、repoDir は clone 先、repoPath は worktree のパスで、別の値を指している。揃えると取り違えを生む | `repoDir` を `~/src/myproj` で5件 | 前の周に既に在った |

</details>
```

実装の判断票は、1行目が `<!-- code-review-result -->`、2行目が `<AI の印>`、題名が `# レビューの判断票（実装）` で、ほかは同じです。

- **2行の印を、本文の先頭に、この順で置きます。前に1文字でも書くと数えられません。並びを変えません。**スクリプトが置くので、自分で書くのは `ROUND` の中身だけです。
- `<!-- design-review-result -->` と `<!-- code-review-result -->` は、CI でレビューの有無を数えているリポジトリのための目印です。数えていないリポジトリでも害はありません。
- 遷移表の件数は、「running-review-loop」の「レビューの回し方」の4段で付け直したあとの件数です。
- 削除の行は、issue に無いものを削った周だけ、遷移表の下へ1行で置きます（スクリプトが `NOTE` から置きます）。
- 指摘の表の1列目には、番号ではなく内容が予想できる短い名前を書きます。
- `<summary>` の次の行と `</details>` の前の行は空けます（スクリプトが空けます）。

### 段0. 前の判断票を探し、今回の周の番号を決める

段0 と段5 は、「running-review-loop」の「毎周やること」の段の番号です。毎周の最初（レビュワーを走らせる前）に叩きます。1周目でも飛ばしません（前に貼った判断票があれば、今回はその続きです）。

```bash
REVIEW_LOOP_AGENT_MARK='<AI の印>' sh '<plugin>/scripts/verdict.sh' find KIND=計画 REPO='<owner>/<repo>' ISSUE=<issue の番号>
# issue が無い作業の計画:          … find KIND=計画 REPO='<owner>/<repo>' TO=手元
# 実装で pull request ができる前:  … find KIND=実装 REPO='<owner>/<repo>' TO=手元
# 実装で pull request ができたあと: … find KIND=実装 REPO='<owner>/<repo>' PR=<番号>
```

| 出た文 | すること |
| --- | --- |
| 「今回は1周目です」「今回は … 周目です」 | 出た `ID=` と `NO=`（と `OWN=no`）で段5 を叩きます。`OWN=no` は、別のアカウントの判断票なので書き換えず、遷移表を写して新しく貼るという意味です。落とすと他人のコメントを書き換えます |
| 「遷移表を読めません」 | 出た `ID=`（と `OWN=no`）と、あなたが数えている今回の周の番号で段5 を叩きます |
| 「手元の置き場に、まだ貼っていない判断票があります」 | 先に下の「貼る先ができたら、置き場の判断票を貼る」の `publish` を叩いてから、段0 をやり直します |
| 末尾に「（置き場の判断票は branch … で書き始めたものです…）」が付いた | 置き場の判断票が、いまの作業の続きか（計画のレビューのあとに作業の branch を切ったなど）を確かめます。続きなら、その文の前の指示どおりに進みます。別の作業の残りなら、使わずに止まって人間に伝えます（実行環境の決まりの「訊いて止まる」） |
| 「判断票を探せませんでした」 | **段5 へ進みません。**前の判断票が無いのではなく、探せなかっただけです。引数を確かめてもう一度叩き、それでも出るなら止まって人間に伝えます（実行環境の決まりの「訊いて止まる」） |

出た番号で、レビュワーへ渡す「何周目か」（「briefing-subagents」）と「何周回すか」を数えます。

人間が方針を変えて数え直すとき（「running-review-loop」の「何周回すか」）だけは、段0 を飛ばし、段5 を `ID=` を空のまま `NO=1`（`TO=手元` のときは `RESET=1` も）で叩いて、判断票を新しく1件にします。

### 段5. 判断票を貼る

**囲みの中身を、1回の Bash の呼び出しでそのまま叩きます。**書き換えるのは、`<AI の印>`・`KIND=` と貼る先（どちらも段0 と同じ）・`ID=` と `NO=` と `OWN=` の右・3つのヒアドキュメントの中身だけです。**段0 が `OWN=no` を出したのに落とすと、別のアカウントの判断票を書き換えます。**置き換え語（`<…>`）を残すと、スクリプトが何も書かずに断ります。

| ヒアドキュメント | 中身 |
| --- | --- |
| `COUNTS` | 今回の周の件数（付け直したあと）を、CRITICAL・HIGH・MEDIUM・LOW の順に1行で |
| `NOTE` | issue に無いものを削った周だけ、削った内容を1行で。削らなかった周は空のまま |
| `ROUND` | 今回の周の中身（貼り上がりの形の、`<details>` の中と同じもの） |

周の番号は書きません。スクリプトが遷移表の最後の行から決めます。**ROUND と NOTE の中に、終わりの語（`ROUND`・`NOTE`・`COUNTS`）だけの行を作りません。**

```bash
COUNTS=$(mktemp)
cat > "$COUNTS" <<'COUNTS'
| <CRITICAL の件数> | <HIGH の件数> | <MEDIUM の件数> | <LOW の件数> |
COUNTS
NOTE=$(mktemp)
cat > "$NOTE" <<'NOTE'
NOTE
ROUND=$(mktemp)
cat > "$ROUND" <<'ROUND'
## 報告: この issue の受け入れ目標と、いまの作業と、残り
…（貼り上がりの形の <details> の中と同じもの）
ROUND
REVIEW_LOOP_AGENT_MARK='<AI の印>' sh '<plugin>/scripts/verdict.sh' post KIND=計画 REPO='<owner>/<repo>' ISSUE=<issue の番号> \
  ID=<段0 が出した ID。前の判断票が無いときと、数え直すときは空のまま> \
  NO=<段0 が出した今回の周の番号。数え直すときは 1> \
  OWN=<段0 が OWN=no を出したときだけ no。出なければ空のまま> \
  COUNTS="$COUNTS" NOTE="$NOTE" ROUND="$ROUND"
```

スクリプトは、前の判断票へ今回の行・削除の行・`<details>` を足し、先頭が2行の印のままで、遷移表の行がちょうど1つ増え、60,000 文字以下であることを確かめてから、同じ呼び出しの中で書き換えます。書き換えられないとき（GitHub のコメントの上限 65,536 文字に近づいたときなど）は、前の周の `<details>` を落とした本文で新しく1件貼ります。数周で届くので、新しく1件になるのは普通に起きることです。

| 出た文 | すること |
| --- | --- |
| 「前の判断票へ書き足しました」「新しく1件貼りました」「遷移表を写して新しく1件貼りました」（`TO=手元` では「手元の置き場。ファイル NN」が付きます。NN は次の段0 が出す `ID=` です） | 次へ進みます |
| 「NO= に今回の周の番号を書いてから」 | `NO=` を直して、もう一度叩きます |
| 「引数を直して、もう一度叩いてください」 | 括弧の中の理由のとおりに直して、もう一度叩きます（COUNTS の形・置き換え語の残り・`ID=` が別の判断票を指している、など）。判断票は書いていません。「手元の置き場に、まだ貼っていない判断票が在ります」なら、先に下の `publish` を叩きます。`ID=` が違うと出たら段0 からやり直します |
| 「貼れませんでした」 | 括弧の中の理由を見ます。60,000 文字なら ROUND を短くして叩き直します。「GitHub へ書けません」などそれ以外は、段0 から1回だけやり直します（通信の失敗でも、書けていることがあります。書けていれば、段0 が次の周の番号を出すので、そのときは叩き直しません）。同じなら、止まって人間に伝えます |

## 貼る先ができたら、置き場の判断票を貼る

pull request を作ったら（「finishing-pull-request」）、draft を外す前に、置き場の判断票を全部貼ります。

```bash
REVIEW_LOOP_AGENT_MARK='<AI の印>' sh '<plugin>/scripts/verdict.sh' publish KIND=実装 REPO='<owner>/<repo>' PR=<番号>
# issue が無い作業で、計画の判断票も置き場に在るとき:
REVIEW_LOOP_AGENT_MARK='<AI の印>' sh '<plugin>/scripts/verdict.sh' publish KIND=計画 REPO='<owner>/<repo>' PR=<番号>
```

| 出た文 | すること |
| --- | --- |
| 「貼りました」「貼るものがありません」 | 次へ進みます（貼る先に同じ本文が在るものは、貼らずに貼り終えた印へ移します） |
| 「貼れませんでした」 | 1回だけやり直します（もう一度叩くと残りだけを貼ります）。同じなら、draft を外さず、止まって人間に伝えます |

以後の周は `PR=<番号>` で探し、書き足します。

## 貼ったら、検査を回し直す

レビュー結果を数える検査（`.github/workflows/` の中で `code-review-result` を検索して当たる workflow）を持つリポジトリでは、その検査は pull request の `opened` / `synchronize` / `reopened` / `ready_for_review` でしか走らないことが多く、コメントを貼っても回り直りません。

- 「finishing-pull-request」で draft を外したときは、それが `ready_for_review` を起こすので、回し直しは要りません。
- 既に draft でない pull request へ貼ったときと、draft を外せずに draft のまま人間へ渡すとき（`gh pr ready` が断られる環境）は、その workflow のいちばん新しい run を回し直します。
- pull request が開いているあいだは、周ごとではなく、収まって判断票を貼り終えたあとに1回だけ回し直します。

```bash
gh api 'repos/<owner>/<repo>/actions/runs?branch=<branch>&per_page=20' --jq '.workflow_runs[] | {id, name, path, status, conclusion, created_at}'
gh api --method POST repos/<owner>/<repo>/actions/runs/<id>/rerun
```

- 検索で1件も当たらない（その検査を持っていない）か、その workflow の run が無いときは、回し直す相手がありません。別の workflow を代わりに選びません。
- 回し直しが 403 で断られ、その run の `status` が `completed` でない（まだ走っている）ときは、そのままでかまいません。走っている run が、貼ったあとの最新の結果を出します。`completed` なのに断られたときは、1回だけ叩き直し、同じなら止まって人間に「Actions の画面で Re-run を押してほしい」と伝えます。
- 結果は pull request の head の commit の check-runs で見ます（`gh api 'repos/<owner>/<repo>/commits/<sha>/check-runs?per_page=100' --jq '.check_runs[] | {name, status, conclusion, started_at}'`）。
- **回し直した直後は、前回の結果（`completed`）が返ることがあります。**`started_at` が回し直したあとの時刻になり、`status` が `completed` になってから結果を読みます。
- 長くかかるときは、待つあいだ黙らず、待っていることを人間に1行で伝えます。
