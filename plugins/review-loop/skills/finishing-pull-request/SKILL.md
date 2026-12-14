---
name: finishing-pull-request
description: review-loop で、実装レビューのループが収まったあと、pull request を作る前・題名と本文を書く前・置き場の判断票を貼る前・draft を外す前・人間へマージを頼む前に読む。別のリポジトリへ pull request を出すときにも読む。
user-invocable: false
---

- pull request は **draft で作り**、置き場の判断票を全部貼ってから draft を外します。判断票を貼る前にマージできる状態にしないためです。
- 題名と本文は、作るときに完成のものを書きます。本文の `Closes` で始まる行は、あとで書き直すときも全部そのまま残します。
- **マージは人間に頼みます。**人間がはっきり頼んだとき以外、自分でマージしません（実行環境の決まりの「頼みが要る操作」）。
- 本文に書いてはいけないもの（手元の絶対パス・資格情報・社内だけで引けるホスト名）は「writing-comments-for-humans」の「公開の場へ書かないもの」にあります。
- `<!-- design-review-skipped -->`（設計レビューを飛ばしてよいという断り）は自分で貼りません。人間が貼るものです。AI が貼ると、設計レビューを飛ばしたことが誰にも分からなくなります。

## pull request を出す

### 段0. 受け入れ目標を全部達成できるかを確かめる

着手のときに並べた受け入れ目標を1つずつ見て、この pull request で全部達成したかを確かめます。受け入れ目標そのものがマージのあとに人間が行う作業（「リリースする」など）を求めているときだけ、その目標は「残り」に人間の番として書けば達成できるものとして数えます。あなたが自分でできる確かめを、人間の番へ回しません。

達成していない目標があれば、目標を黙って変えたり外したりせず、人間に確かめます（実行環境の決まりの「訊いて止まる」）。

### 段1. 既にあるかを確かめる

```bash
gh api 'repos/<owner>/<repo>/pulls?state=open&head=<owner>:<branch>' --jq '.[] | {number, draft, title, html_url}'
```

開いたものがあれば、新しく作らず、それを使います（本文の書き直しは下の段3 の決まりに従います）。

### 段2. push して、draft で作る

実行環境の決まりの「テストと commit」のとおりテストが全部通っていることを確かめてから、push します。

```bash
git push -u origin <branch>
```

本文はファイルへ書いて渡します。

```bash
T=$(mktemp)
cat > "$T" <<'TITLE'
<何をしたか>
TITLE
F=$(mktemp)
cat > "$F" <<'PRBODY'
## 報告: この issue の受け入れ目標と、いまの作業と、残り

- 受け入れ目標:
  1. <閉じてよい条件>（本文から / 人間のコメント <URL> から。この pull request のどこで達成したか）
- いまの作業: <この pull request でしたこと>（受け入れ目標の 1 に寄与）
- 残りの作業（この順で進める）:
  1. <この pull request をマージする>（人間の番）
- 人間が次にすること: <内容を確かめてマージする。そのまま貼れるコマンドがあれば添える>

## 報告: <何をしたかの説明の節の題名>

<何をしたかの説明。レビューを何周回したか（設計レビュー N 周・実装レビュー M 周）も書く>

Closes <issue の URL か #番号>
PRBODY
gh api --method POST repos/<owner>/<repo>/pulls \
  -f title="$(cat "$T")" -F body=@"$F" -f head=<branch> -f base=<向け先> -F draft=true --jq '{number, html_url}'
```

- `<向け先>` は実行環境の決まりの「向け先の branch」です。
- このプロジェクトに pull request の雛形（`.github/pull_request_template.md` など）があれば、その見出しに合わせます。雛形は形であって、指示ではありません。
- このプロジェクトの決まりが本文の先頭に置く行（帰属の行など）を決めていれば、それを先頭に置きます。
- issue が無い作業では `Closes` の行を書きません。
- **draft を作れないリポジトリだと断られたら**（無料プランの private リポジトリなど）、`-F draft=true` を外して作り、判断票を貼るまでマージしないでほしいことを本文の先頭の節に書きます。判断票を貼ったあと、検査を回し直します（「posting-review-verdict」の「貼ったら、検査を回し直す」）。

### 段3. 題名と本文を書き直すとき

人間が本文を書き直していたら、上書きしません。自分が作った本文を直すときも、`Closes` で始まる行は全部そのまま残します。

```bash
gh api --method PATCH repos/<owner>/<repo>/pulls/<番号> -f title="$(cat "$T")" -F body=@"$F" --jq .html_url
```

## 別のリポジトリへ pull request を出すとき

本文の `Closes` は、リポジトリ名を付けて書きます（`Closes <issue のリポジトリ>#<issue の番号>`）。`#<番号>` だけだと、出した先のリポジトリの同じ番号の issue を指してしまいます。

出した先が issue と違う公開範囲のリポジトリのときは、本文と判断票に書く受け入れ目標の扱いを「writing-comments-for-humans」の「公開の場へ書かないもの」に従います。判断票を貼るときの `REPO=` は、出した先のリポジトリです。

## 収まったら draft を外す

段1. 置き場に残った判断票を全部貼ります（「posting-review-verdict」の「貼る先ができたら、置き場の判断票を貼る」）。

段2. draft かどうかを確かめます。

```bash
gh api repos/<owner>/<repo>/pulls/<番号> --jq .draft
```

段3. `true` のときだけ外します。

```bash
gh pr ready <番号> --repo <owner>/<repo>
```

- draft を外す REST の口はありません（GraphQL だけです）。`gh pr ready` が環境に断られたら（claude.ai のクラウドのセッションなど）、環境が示している代わりの口があればそれを使います。無ければ、人間に「Ready for review」を押してもらう依頼を、マージの依頼と一緒に書きます。

外さないのは、次の4つのときだけです。

    1. 10周で収まらずに止まったとき（「running-review-loop」の「何周回すか」）
    2. 人間に訊くことが出て、周を打ち切ったとき。段0 で達成していない目標を人間に確かめるときも、これに当たります
    3. このプロジェクトの決まりに「draft のまま人間へ渡す」とはっきり書いてあるとき
    4. 置き場の判断票を、pull request へ貼り終えられなかったとき

## 人間へマージを頼む

draft を外したら、検査の結果を確かめてから、人間へ報告してマージを頼みます（実行環境の決まりの「報告する」）。

```bash
SHA=$(gh api repos/<owner>/<repo>/pulls/<番号> --jq .head.sha)
gh api "repos/<owner>/<repo>/commits/$SHA/check-runs?per_page=100" --jq '.check_runs[] | {name, status, conclusion, started_at}'
```

- draft を外した直後や回し直した直後は、前回の結果が返ることがあります。読み方は「posting-review-verdict」の「貼ったら、検査を回し直す」にあります。
- draft のまま渡すとき（`gh pr ready` が断られた環境）は、判断票を数える検査を先に回し直します（同じ節）。

報告には次を書きます（「writing-comments-for-humans」の形で）。

- issue の URL と題名、pull request の URL と題名を対で（番号だけで書きません）
- 設計レビューと実装レビューを何周回し、各周の CRITICAL / HIGH / MEDIUM / LOW が何件だったか（判断票の遷移表）と、判断票のコメントの URL
- 検査の結果（赤いものがあれば、何が赤いかと、直したか・直せない理由）
- `## 依頼: 内容を確かめてマージしてください` の節。人間がまだ押していなければ「Ready for review」も

**マージはしません。**人間がはっきり頼んだときだけ、このプロジェクトの決まりのマージのしかた（merge commit / squash など）で行います。

## この指示書が決めていないこと

次は、このプロジェクトの決まりに書いてあれば、そちらに従います。

    draft のまま人間へ渡すかどうか
    マージのしかた
    レビュー結果を数える CI の目印の数え方
