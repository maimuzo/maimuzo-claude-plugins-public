#!/bin/sh
# 判断票を探す・書き足す・手元の置き場から貼る（スキル「posting-review-verdict」）。
#
# GitHub へは `gh api`（REST）だけで触る。`gh pr` / `gh issue` は使わない。
# claude.ai のクラウドのセッションなど、GraphQL を通さない環境でも同じに動かすためである。
#
# 使い方:
#   sh verdict.sh find    KIND=<計画|実装> REPO=<owner/repo> (ISSUE=<番号> | PR=<番号> | TO=手元)
#   sh verdict.sh post    KIND=<計画|実装> REPO=<owner/repo> (ISSUE=<番号> | PR=<番号> | TO=手元) \
#                         ID=<find が出した ID> NO=<find が出した周の番号> COUNTS=<ファイル> ROUND=<ファイル> [NOTE=<ファイル>] [OWN=no] [RESET=1]
#   sh verdict.sh publish KIND=<計画|実装> REPO=<owner/repo> (PR=<番号> | ISSUE=<番号>)
#
#   KIND=     計画 か 実装
#   REPO=     貼る先の issue か pull request があるリポジトリ（owner/repo）。TO=手元 のときも、あとで貼る先を書く
#   ISSUE=    貼る先の issue の番号（計画の判断票をふだん貼る先）
#   PR=       貼る先の pull request の番号（実装の判断票をふだん貼る先）
#   TO=手元   まだ貼る先が無いとき。git の管理ディレクトリの中の置き場へ書く（commit に混ざらない）
#   ID=       find が出した ID。前の判断票が無いときと、数え直すときは空のまま
#   NO=       find が出した今回の周の番号。数え直すときは 1
#   COUNTS=   今回の周の件数を1行で書いたファイル（| C | H | M | L |）
#   NOTE=     削った内容を1行で書いたファイル。削らなかった周は省くか空のファイル
#   ROUND=    今回の周の中身（<details> の中と同じもの）を書いたファイル
#   OWN=no    find が出したとき（前の判断票が別のアカウントのもの）。書き換えずに、遷移表を写して新しく貼る
#   RESET=1   TO=手元 で数え直すとき
#
# 環境変数:
#   REVIEW_LOOP_AGENT_MARK  AI が書いたことを示す印。既定は `<!-- review-loop:agent -->`
#   REVIEW_LOOP_STORE       手元の置き場のディレクトリ名。既定は `review-loop-verdicts`
#
# 判断票の先頭の2行の印:
#   計画  1行目 <AI の印>                    2行目 <!-- design-review-result -->
#   実装  1行目 <!-- code-review-result -->  2行目 <AI の印>
#
# 出力は1行（gh が出すものを除く）。出た文ごとにすることは、posting-review-verdict の SKILL.md の表にある。
# 終了コード: 0 = 済んだ / 1 = 貼れなかった・探せなかった / 2 = 引数の誤り（何も書いていない）

AGENT_MARK=${REVIEW_LOOP_AGENT_MARK:-'<!-- review-loop:agent -->'}
STORE=${REVIEW_LOOP_STORE:-review-loop-verdicts}

CMD=$1
[ $# -gt 0 ] && shift
KIND= REPO= ISSUE= PR= TO= ID= NO= COUNTS= NOTE= ROUND= OWN= RESET=
for a in "$@"; do
  case "$a" in
    KIND=*) KIND=${a#KIND=} ;;
    REPO=*) REPO=${a#REPO=} ;;
    ISSUE=*) ISSUE=${a#ISSUE=} ;;
    PR=*) PR=${a#PR=} ;;
    TO=*) TO=${a#TO=} ;;
    ID=*) ID=${a#ID=} ;;
    NO=*) NO=${a#NO=} ;;
    COUNTS=*) COUNTS=${a#COUNTS=} ;;
    NOTE=*) NOTE=${a#NOTE=} ;;
    ROUND=*) ROUND=${a#ROUND=} ;;
    OWN=*) OWN=${a#OWN=} ;;
    RESET=*) RESET=${a#RESET=} ;;
    *) echo "引数を直して、もう一度叩いてください（知らない引数があります: $a）"; exit 2 ;;
  esac
done

argerr() { echo "引数を直して、もう一度叩いてください（$1）"; exit 2; }

case "$CMD" in find | post | publish) ;; *) argerr "1つ目は find / post / publish のどれかです" ;; esac
case "$KIND" in 計画 | 実装) ;; *) argerr "KIND= は 計画 か 実装 です" ;; esac
case "$REPO|$ISSUE|$PR|$ID|$NO" in *'<'* | *'>'*) argerr "置き換え語（<…>）が残っています" ;; esac
case "$REPO" in */*) ;; *) argerr "REPO= は owner/repo の形です" ;; esac
case "$TO" in '' | 手元) ;; *) argerr "TO= は 手元 だけです" ;; esac
for v in "$ISSUE" "$PR"; do
  case "$v" in '' ) ;; *[!0-9]*) argerr "ISSUE= と PR= は番号だけを書きます" ;; esac
done
if [ "$CMD" = publish ]; then
  [ -z "$TO" ] || argerr "publish に TO= は要りません"
  { [ -n "$PR" ] && [ -z "$ISSUE" ]; } || { [ -z "$PR" ] && [ -n "$ISSUE" ]; } || argerr "publish には PR= か ISSUE= のどちらか1つが要ります"
else
  n=0
  [ -n "$ISSUE" ] && n=$((n + 1))
  [ -n "$PR" ] && n=$((n + 1))
  [ -n "$TO" ] && n=$((n + 1))
  [ "$n" -eq 1 ] || argerr "ISSUE= / PR= / TO=手元 のどれか1つが要ります"
fi

if [ "$KIND" = 実装 ]; then
  M1='<!-- code-review-result -->'; M2=$AGENT_MARK; TITLE='# レビューの判断票（実装）'; SUB=impl
else
  M1=$AGENT_MARK; M2='<!-- design-review-result -->'; TITLE='# レビューの判断票（計画）'; SUB=plan
fi
# jq と grep -E へ渡す正規表現。印に正規表現の記号が入っても文字として当たるように逃がす。
esc() { printf '%s' "$1" | sed 's/[][\.*^$?+(){}|/]/\\&/g'; }
HEAD_RE="^[[:space:]]*$(esc "$M1")[[:space:]]*$(esc "$M2")"
JQ_RE="^[ \\t\\r\\n]*$(esc "$M1" | sed 's/\\/\\\\/g')[ \\t\\r\\n]*$(esc "$M2" | sed 's/\\/\\\\/g')"

GITDIR=$(git rev-parse --absolute-git-dir 2>/dev/null)
# 置き場は branch ごとに分ける。前の作業で貼らずに残ったものを、次の作業の続きとして数えないため。
BRANCH=$(git branch --show-current 2>/dev/null | sed 's#[^A-Za-z0-9._-]#_#g')
[ -n "$BRANCH" ] || BRANCH=_detached
BASE=
DIR=
[ -n "$GITDIR" ] && BASE=$GITDIR/$STORE/$BRANCH && DIR=$BASE/$SUB
files() { ls "$DIR" 2>/dev/null | grep -E '^[0-9]+\.md$' | sort -n; }

# 遷移表の最後の行の周の番号（<details> より前だけを見る）。無ければ 0。
last_round() { awk '/^<details>/ { exit } /^[|] *[0-9]+周目 *[|]/ { n = $0; sub(/^[|] */, "", n); sub(/周目.*/, "", n); last = n + 0 } END { print last + 0 }' "$1"; }
rows() { awk '/^<details>/ { exit } /^[|] *[0-9]+周目 *[|]/ { n++ } END { print n + 0 }' "$1"; }

TARGET=${PR:-$ISSUE}
VIEWER=
# 自分の login。読めなければ空のまま非0（呼び出し元が止まる）。
viewer() {
  [ -n "$VIEWER" ] && return 0
  VIEWER=$(gh api user --jq .login 2>/dev/null) || VIEWER=
  case "$VIEWER" in '' | *[!A-Za-z0-9-]*) VIEWER=; return 1 ;; esac
}

# 貼る先の、印で始まる最新の判断票を1行で返す: "<ID> <own|other>"。無ければ空。失敗は非0。
# 計画は自分が書いたものだけ、実装は自分か OWNER / MEMBER / COLLABORATOR のものを候補にする。
# POSIX sh には pipefail が無いので、gh の出力はファイルへ受けてから終了コードを見る。
latest_remote() {
  viewer || return 1
  _t=$(mktemp) || return 1
  gh api "repos/$REPO/issues/$TARGET/comments?per_page=100" --paginate \
    --jq ".[] | select(((.body // \"\") | test(\"$JQ_RE\")) and ((.user.login == \"$VIEWER\") or (\"$KIND\" == \"実装\" and (.author_association == \"OWNER\" or .author_association == \"MEMBER\" or .author_association == \"COLLABORATOR\")))) | \"\(.id) \(if .user.login == \"$VIEWER\" then \"own\" else \"other\" end)\"" \
    > "$_t" 2>/dev/null || { rm -f "$_t"; return 1; }
  # 1行は「数字 own|other」だけのはず。違う行（gh が標準出力へ出した誤りなど）があれば失敗とみなす。
  if grep -Evq '^[0-9]+ (own|other)$' "$_t"; then rm -f "$_t"; return 1; fi
  tail -n 1 "$_t"; rm -f "$_t"
}
# コメント1件の本文を、改行を LF にして $2 へ書く。失敗は非0。
get_body() {
  gh api "repos/$REPO/issues/comments/$1" --jq .body > "$2.raw" 2>/dev/null || return 1
  tr -d '\r' < "$2.raw" | sed '/[^[:space:]]/,$!d' > "$2"
}

case "$CMD" in
find)
  if [ -n "$TO" ]; then
    [ -n "$DIR" ] || { echo "判断票を探せませんでした（git のリポジトリの中で叩いてください）。1周目として貼らないでください"; exit 1; }
    F=$(files | tail -n 1)
    if [ -z "$F" ]; then
      echo "前の判断票はありません。今回は1周目です。post は ID= を空のまま、NO=1 で叩きます"
    else
      ID=$(expr "${F%.md}" + 0)
      L=$(last_round "$DIR/$F")
      if [ "$L" -gt 0 ]; then
        echo "前の判断票があります。今回は $((L + 1)) 周目です。post は ID=$ID NO=$((L + 1)) で叩きます"
      else
        echo "前の判断票はありますが、遷移表を読めません。post は ID=$ID と、あなたが数えている今回の周の番号で叩きます"
      fi
    fi
    exit 0
  fi
  if ! GOT=$(latest_remote); then
    echo "判断票を探せませんでした（gh api が失敗したか、自分の login を読めません）。1周目として貼らないでください"; exit 1
  fi
  if [ -z "$GOT" ]; then
    if [ -n "$DIR" ] && [ -n "$(files)" ]; then
      echo "手元の置き場に、まだ貼っていない判断票があります。先に publish を叩いてから、find をやり直してください"; exit 0
    fi
    echo "前の判断票はありません。今回は1周目です。post は ID= を空のまま、NO=1 で叩きます"; exit 0
  fi
  ID=${GOT%% *}; WHO=${GOT#* }
  OWNARG=; [ "$WHO" = own ] || OWNARG=' OWN=no'
  T=$(mktemp)
  if ! get_body "$ID" "$T"; then
    echo "判断票を探せませんでした（判断票 $ID を読めません）。1周目として貼らないでください"; exit 1
  fi
  L=$(last_round "$T")
  if [ "$L" -gt 0 ]; then
    echo "前の判断票があります。今回は $((L + 1)) 周目です。post は ID=$ID NO=$((L + 1))$OWNARG で叩きます"
  else
    echo "前の判断票はありますが、遷移表を読めません。post は ID=$ID$OWNARG と、あなたが数えている今回の周の番号で叩きます"
  fi
  exit 0
  ;;
publish)
  [ -n "$DIR" ] || { echo "貼れませんでした（git のリポジトリの中で叩いてください）"; exit 1; }
  LIST=$(files)
  [ -n "$LIST" ] || { echo "貼るものがありません（手元の置き場は空です）"; exit 0; }
  DONE_DIR=$BASE/published-$SUB
  mkdir -p "$DONE_DIR" || { echo "貼れませんでした（置き場に書けません）"; exit 1; }
  # 二重に貼らないため、貼る先に在る判断票（印で始まるもの）の本文を先に読む。
  EX=$(mktemp -d) || { echo "貼れませんでした（一時ディレクトリを作れません）"; exit 1; }
  if ! gh api "repos/$REPO/issues/$TARGET/comments?per_page=100" --paginate \
    --jq ".[] | select((.body // \"\") | test(\"$JQ_RE\")) | .id" > "$EX/ids" 2>/dev/null \
    || grep -Evq '^[0-9]+$' "$EX/ids"; then
    echo "貼れませんでした（貼る先のコメントを読めず、二重に貼らないか確かめられません）"; exit 1
  fi
  norm() { tr -d '\r' < "$1" | sed -e '/[^[:space:]]/,$!d' -e 's/[[:space:]]*$//' | awk 'NF { for (; b > 0; b--) print ""; print; next } { b++ }'; }
  for id in $(cat "$EX/ids"); do
    get_body "$id" "$EX/$id" || { echo "貼れませんでした（判断票 $id を読めず、二重に貼らないか確かめられません）"; exit 1; }
    norm "$EX/$id" > "$EX/$id.n"
  done
  n=0
  for f in $LIST; do
    if ! head -n 3 "$DIR/$f" | tr '\n' ' ' | grep -Eq "$HEAD_RE"; then
      echo "貼れませんでした（ファイル $f の先頭が2行の印ではありません。手で直さず、数え直してください）"; exit 1
    fi
    norm "$DIR/$f" > "$EX/local.n"
    dup=
    for id in $(cat "$EX/ids"); do cmp -s "$EX/local.n" "$EX/$id.n" && dup=1 && break; done
    if [ -z "$dup" ]; then
      if ! gh api --method POST "repos/$REPO/issues/$TARGET/comments" -F body=@"$DIR/$f" --jq .html_url > /dev/null; then
        echo "貼れませんでした（ファイル $f を貼れません。残りは置き場に在ります。もう一度叩くと残りだけを貼ります）"; exit 1
      fi
      n=$((n + 1))
    fi
    mv "$DIR/$f" "$DONE_DIR/$(date +%Y%m%d%H%M%S)-$f" \
      || { echo "貼れませんでした（ファイル $f を貼り終えた印へ移せません。もう一度叩くと、同じものは貼らずに移します）"; exit 1; }
  done
  if [ "$n" -gt 0 ]; then echo "貼りました（$n 件）"; else echo "貼るものがありません（同じ判断票が貼る先に在ります）"; fi
  exit 0
  ;;
esac

# ここから post。
[ -n "$NOTE" ] || NOTE=/dev/null
for f in "$COUNTS" "$NOTE" "$ROUND"; do
  if [ -z "$f" ] || [ ! -r "$f" ]; then
    argerr "COUNTS= と ROUND= には、読めるファイルを渡します: ${f:-空}"
  fi
done
if [ -z "$TO" ] && [ -n "$DIR" ] && [ -n "$(files)" ]; then
  # 手元に残りが在るまま貼る先へ書き足すと、残りの周が貼られないまま遷移表が先へ進む。
  argerr "手元の置き場に、まだ貼っていない判断票が在ります。先に publish を叩いてから、find からやり直します"
fi
if [ -n "$TO" ]; then
  [ -n "$DIR" ] || argerr "TO=手元 は git のリポジトリの中で叩きます"
  mkdir -p "$DIR" || { echo "貼れませんでした（置き場に書けません）"; exit 1; }
  if [ -z "$ID" ] && [ "$RESET" != 1 ] && [ -n "$(files)" ]; then
    argerr "置き場に判断票が在ります。find からやり直します。数え直すなら RESET=1 を足します"
  fi
fi

OLD=$(mktemp)
NEW=$(mktemp)
# 前の判断票（OLD）へ、今回の行・削除の行・<details> を足して NEW を作る。
#   keep=1 なら前の周の <details> を残す。first>0 なら OLD は空の遷移表で、その番号から始める。
build() {
  awk -v keep="$1" -v first="$2" -v countsf="$COUNTS" -v notef="$NOTE" -v roundf="$ROUND" '
    { l[NR] = $0 }
    !fd && /^<details>/ { fd = NR }
    !fd && /^[|] *[0-9]+周目 *[|]/ { lt = NR; n = $0; sub(/^[|] */, "", n); sub(/周目.*/, "", n); last = n + 0 }
    !fd && /^[|] *---/ { sep = NR }
    END {
      if (first) { lt = sep; last = first - 1; fd = NR + 1 }
      if (!fd || !lt) exit 3
      if ((getline c < countsf) <= 0 || c !~ /^[|]( *[0-9]+ *[|]){4} *$/) exit 4
      no = last + 1
      for (i = 1; i <= lt; i++) print l[i]
      print "| " no "周目 " c
      e = fd - 1
      while (e > lt && l[e] ~ /^[ \t]*$/) e--
      for (i = lt + 1; i <= e; i++) print l[i]
      k = 0
      while ((getline r < notef) > 0) if (r != "") { if (!k && e == lt) print ""; print "- " no "周目で削除: " r; k = 1 }
      print ""
      if (keep) { for (i = fd; i <= NR; i++) print l[i]; print "" }
      print "<details>"; print "<summary>" no "周目</summary>"; print ""
      while ((getline r < roundf) > 0) print r
      print ""; print "</details>"
    }' "$OLD" > "$NEW"
}
# 先頭が2行の印のままで、遷移表の行がちょうど1つ増え、60,000 文字以下であること（GitHub の上限は 65,536）。
ok() {
  N=$(LC_ALL=C.UTF-8 wc -m < "$NEW" | tr -d ' ')
  if [ "$N" -le 0 ] || [ "$N" -gt 60000 ]; then REASON="60,000 文字を超えます（$N 文字）"; return 1; fi
  head -n 3 "$NEW" | tr '\n' ' ' | grep -Eq "$HEAD_RE" || { REASON="先頭が2行の印になりません"; return 1; }
  [ "$(rows "$NEW")" -eq $(( $(rows "$OLD") + 1 )) ] || { REASON="遷移表の行がちょうど1つ増えません"; return 1; }
}
fname() { awk -v n="$1" 'BEGIN { printf "%02d.md", n + 0 }'; }
# 次の番号。0 を詰めた名前を $(( )) へ渡すと 08 が8進数として落ちるので、awk で10進数として足す。
next_file() {
  n=$(ls "$DIR" "$BASE/published-$SUB" 2>/dev/null | sed -n 's/^\(.*-\)\{0,1\}\([0-9][0-9]*\)\.md$/\2/p' | sort -n | tail -n 1)
  awk -v n="${n:-0}" 'BEGIN { printf "%02d.md", n + 1 }'
}
# 置き場のファイルを、同じディレクトリの一時ファイルから差し替える（途中で落ちても元が残る）。
put_file() { t=$(mktemp "$DIR/.put.XXXXXX" 2>/dev/null) && cat "$NEW" > "$t" && mv "$t" "$DIR/$1"; }
WHERE=
post_new() {
  if [ -n "$TO" ]; then
    f=$(next_file) && put_file "$f" && WHERE="（手元の置き場。ファイル ${f%.md}）"
  else
    gh api --method POST "repos/$REPO/issues/$TARGET/comments" -F body=@"$NEW" --jq .html_url > /dev/null
  fi
}

DONE=
case "$ID" in
  '' | *[!0-9]*) ;;
  *)
    if [ -n "$TO" ]; then
      cat "$DIR/$(fname "$ID")" > "$OLD" 2>/dev/null || argerr "置き場に ID= のファイルがありません。find から叩き直します"
    else
      get_body "$ID" "$OLD" || { echo "貼れませんでした（前の判断票 $ID を読めません。find からやり直します）"; exit 1; }
    fi
    if head -n 3 "$OLD" | tr '\n' ' ' | grep -Eq "$HEAD_RE"; then
      if [ -n "$TO" ] && build 1 0 && ok && put_file "$(fname "$ID")"; then
        DONE=1; echo "前の判断票へ書き足しました（$N 文字。手元の置き場）"
      elif [ -z "$TO" ] && [ "$OWN" != no ] && build 1 0 && ok \
        && gh api --method PATCH "repos/$REPO/issues/comments/$ID" -F body=@"$NEW" > /dev/null; then
        DONE=1; echo "前の判断票へ書き足しました（$N 文字）"
      elif build 0 0 && ok && post_new; then
        DONE=1; echo "前の判断票へ書き足せないので、遷移表を写して新しく1件貼りました$WHERE"
      fi
    fi
    ;;
esac
if [ -z "$DONE" ]; then
  case "$NO" in
    '' | *[!0-9]* | 0) echo "NO= に今回の周の番号を書いてから、もう一度叩いてください"; exit 1 ;;
  esac
  printf '%s\n%s\n%s\n\n| 周 | CRITICAL | HIGH | MEDIUM | LOW |\n| --- | --- | --- | --- | --- |\n\n' "$M1" "$M2" "$TITLE" > "$OLD"
  REASON=
  if build 0 "$NO" && ok && post_new; then
    echo "新しく1件貼りました（${NO}周目から）$WHERE"
  else
    [ -n "$REASON" ] || REASON="COUNTS= の形（| C | H | M | L |）か、書き込みを確かめてください"
    echo "貼れませんでした（$REASON）"; exit 1
  fi
fi
