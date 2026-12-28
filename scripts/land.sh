#!/bin/sh
# 担当のセッションから届いた変更を main に入れる（PM が使う）。
#   scripts/land.sh <変更ID>
# main と変更をつなぐマージのコミットを作り、衝突が無く検査が通れば main をそこへ進める。
# WHY マージ: 担当の変更を載せ直す（rebase）と、担当の作業コピーが書き換わって stale になり、
# 担当がファイルを書いている最中だと、同じ変更が2つに分かれる（divergent）。マージなら担当のコミットを書き換えない。
# 止まるときは、理由ごとに決まった印を付けて「land: [印] 文」を出す（land-test.sh は印で照らし、文を直しても落ちない）。
set -eu
cd "$(dirname "$0")/.."
# 既定のワークスペース（.git のある場所）では動かさない。jj を打つと git の HEAD が動き、ほかのワークスペースの作業コピーの親が
# 付け替わる。PM 用のワークスペースへの cd を打ち間違えて、ここで取り込みを始めたことがある（2026-12-07）
if [ -e .git ]; then
  echo "land: [colocated] 既定のワークスペースでは動かさない。PM 用のワークスペース（pm-land）の scripts/land.sh を打つ" >&2
  exit 1
fi
# 同時に走らせない。3 つを同時に走らせ、ある land が main を、別の land が作った衝突のコミットへ動かした
# （2026-12-08）。作業コピーの確かめより先に取る（走っている land の検査が書いた .mbti を、作業コピーの変更と
# 取り違えて止まらないように）。ロックは、どのワークスペースからも同じ場所になるよう、リポジトリの .jj/repo に置く
# （ほかのワークスペースの .jj/repo は、リポジトリの .jj/repo の絶対パスを書いたファイル）
if [ -f .jj/repo ]; then
  repo="$(cat .jj/repo)"
else
  repo="$(pwd)/.jj/repo"
fi
lock="$repo/land-lock"
if ! mkdir "$lock" 2>/dev/null; then
  echo "land: [locked] ほかの land.sh が走っている（$lock がある）。終わってから打つ。走っていないのに残っていれば rmdir する" >&2
  exit 1
fi
# マージを作った後に、main を動かす前に終わったら（stop でも、set -e で落ちたコマンドでも）、マージを捨て、作業コピーを
# main に戻す。abandon だけだと @ が main と rev を親にする空のマージに残り、作業コピーに rev のファイルが残る。rev が
# land.sh 自体を 0 バイトにしていれば、打ち直しは空のスクリプトを走らせ、何もせずに exit 0 で終わる。捨てるのは控えた
# マージで、@ ではない（検査の間に @ が別のコミットに替わっていると、@ を捨ててもマージが見えるヘッドに残る）
merge=""
landed=no
stopped=no
cleanup() {
  status=$?
  if [ -n "$merge" ] && [ "$landed" = no ]; then
    if [ "$stopped" = no ]; then
      echo "land: [crashed] マージを作った後に途中で落ちた（終わり方 ${status}）。main は動かしていない" >&2
    fi
    if ! jj abandon "$merge" >&2 || ! jj new main >&2; then
      echo "land: マージ $merge を捨てられなかった。jj abandon $merge と jj new main を手で打つ" >&2
    fi
  fi
  rmdir "$lock" 2>/dev/null || true
  [ -z "${main_copy:-}" ] || rm -f "$main_copy"
}
trap cleanup EXIT
# 作業コピー（@）に変更があれば止める。jj new は、作業コピーの変更を main から外れたコミットに置き去りにし、
# 取り込みの後で気づけない（書きかけの文書も、壊れた作業コピーも）
if [ -n "$(jj diff -r @ --name-only)" ]; then
  echo "land: [dirty] 作業コピー（@）に変更がある。jj new が main の外に置き去りにするので止める（jj diff -r @ で見る）" >&2
  jj diff -r @ --stat >&2
  exit 1
fi
rev="$1"
if [ -z "$(jj log --no-graph -r "main..$rev" -T 'change_id.short()')" ]; then
  echo "land: [landed] $rev はもう main に入っている" >&2
  exit 1
fi
desc="$(jj log --no-graph -r "$rev" -T 'description.first_line()')"
jj new main "$rev" -m "merge: $desc"
# このマージと、作った時点の main と中身を控える。main を動かす直前と、止めるとき（cleanup）に使う
merge="$(jj log --no-graph -r @ -T 'change_id')"
merged_at="$(jj log --no-graph -r @ -T 'commit_id')"
main_at="$(jj log --no-graph -r main -T 'commit_id')"
parents_want="$(jj log --no-graph -r "main | ($rev)" -T 'commit_id ++ "\n"' | sort)"
# マージを作った後に止めるときは、ここを通す。マージを捨てるのは cleanup（EXIT の trap）がする
# $1 は止まる理由の印、$2 は文
stop() {
  stopped=yes
  echo "land: [$1] $2" >&2
  exit 1
}
# 取り込む変更が、main で中身のあったファイルを 0 バイトにしていれば止める。エージェントの書き出しの誤りで
# 全ファイルが 0 バイトになった作業コピーがあった（2026-12-08）。それがコミットされて届くと、空の check.sh は
# 何も確かめずに通る。変えたファイル（M）だけを見る。足した空のファイルと消したファイルは止めない。
# 名前を変えて空にしたファイルは、jj が D と A の 2 行に分けるので拾わない（書き出しの誤りは名前を変えない）
# 意図して空にするファイルの逃げ道は置かない。要らなくなったファイルは空にせずに消す（消すのは D で、ここで止まらない）
main_copy="$(mktemp "${TMPDIR:-/tmp}/land-main.XXXXXX")"
emptied="$(jj diff --from main --to @ --summary | while IFS= read -r line; do
  case "$line" in
    ("M "*) f="${line#M }" ;;
    (*) continue ;;
  esac
  [ -f "$f" ] && [ ! -s "$f" ] || continue
  quoted="$(printf '%s' "$f" | sed 's/[\\"]/\\&/g')"
  # 読めなければ「main で空だった」と区別できないので、止める側に数える
  if ! jj file show -r main -- "root-file:\"$quoted\"" >"$main_copy" 2>/dev/null; then
    printf ' %s（main の中身を読めない）' "$f"
  elif [ -s "$main_copy" ]; then
    printf ' %s' "$f"
  fi
done)"
if [ -n "$emptied" ]; then
  stop emptied "$rev は、中身のあったファイルを 0 バイトにする。壊れた作業コピーから来たとみて止める:$emptied"
fi
# 生成物の .mbti だけの衝突は、moon info で作り直して解く。
if [ "$(jj log --no-graph -r @ -T 'conflict')" = "true" ] && ! jj resolve --list | grep -v 'pkg.generated.mbti' | grep -q .; then
  moon info
fi
# WHY: check.sh の moon info が衝突した .mbti を作り直すので、検査だけでは衝突に気づかない。先に見る。
if [ "$(jj log --no-graph -r @ -T 'conflict')" = "true" ]; then
  stop conflict "$rev は main と衝突する。担当に main の上で直してもらう"
fi
if ! ./scripts/check.sh; then
  stop check "検査が通らなかったので main は動かしていない"
fi
# 入口から動かす検査。release のビルドが要り数秒ずつかかるので、check.sh でなくここで、関わる変更のときだけ回す。
# どの検査も、始めに自分で release のビルドを打つ（手で打っても前のビルドで通らないように）。
changed() { [ -n "$(jj diff --name-only --from main --to @ -- "$@")" ]; }
# CLI とサーバーのバイナリが作られる元（ソースのファイルだけ）を変えたか。src の下はどれも CLI かサーバーが読むので、
# パッケージを並べずに src ごと見る（並べると、チャネルが頼る cmd/local と src/view を足し忘れ、e2e が走らなかった）。
native_changed() {
  changed 'glob:"{src,cmd/xcel,cmd/xcel-serve,cmd/local}/**/*.{mbt,c}"' \
    'glob:"{src,cmd/xcel,cmd/xcel-serve,cmd/local}/**/moon.pkg"' moon.mod "$@"
}
# CLI かサーバーのバイナリが変わりうるときは、編集の種類ごとに保存したファイルを ECMA-376 の XSD と部品の整合で確かめる
if native_changed scripts/save-validate.sh; then
  if ! scripts/save-validate.sh >"${TMPDIR:-/tmp}/land-save-validate.log" 2>&1; then
    grep -v '"errors":\[\],' "${TMPDIR:-/tmp}/land-save-validate.log" >&2 || true
    stop save-validate "保存したファイルの検査（scripts/save-validate.sh）が通らなかったので main は動かしていない"
  fi
fi
# CLI かサーバーのバイナリが変わりうるときは、コメントのチャネルとサーバーの見つけ方を偽の Claude Code で端から端まで確かめる
if native_changed scripts/channel-e2e.py; then
  if ! python3 -I scripts/channel-e2e.py >&2; then
    stop channel "チャネルの確かめ（scripts/channel-e2e.py）が通らなかったので main は動かしていない"
  fi
fi
# CLI かサーバーのバイナリか、撮影のページ（web）が変わりうるときは、xcel shot を本物の xcel-serve と CLI と偽の Chrome で確かめる
if native_changed web scripts/shot-e2e.py; then
  if ! python3 -I scripts/shot-e2e.py >&2; then
    stop shot "xcel shot の確かめ（scripts/shot-e2e.py）が通らなかったので main は動かしていない"
  fi
fi
# main を動かす直前に、動かす先（@）が、この land の作ったマージのままかを確かめる。同時の land はロックが
# 防ぐが、ロックを通らない jj（検査の中の jj、手で打った jj）で作業コピーか main が動くと、衝突のコミットや
# 空のコミットへ main を動かしてしまう。マージは change_id で比べる（検査の moon info が .mbti を書き換えて
# 中身が変わるのは通す）
if [ "$(jj log --no-graph -r @ -T 'conflict')" = "true" ]; then
  stop target-conflict "main を動かす先（@）が衝突している。検査の間に作業コピーが変わったので止める"
fi
if [ "$(jj log --no-graph -r @ -T 'change_id')" != "$merge" ]; then
  stop target-replaced "main を動かす先（@）がこの land のマージでない。検査の間に作業コピーが変わったので止める"
fi
if [ "$(jj log --no-graph -r main -T 'commit_id')" != "$main_at" ]; then
  stop main-moved "検査の間に main が動いたので止める。打ち直す"
fi
if [ "$(jj log --no-graph -r 'parents(@)' -T 'commit_id ++ "\n"' | sort)" != "$parents_want" ]; then
  stop target-parents "main を動かす先（@）の親が、main と $rev でない。検査の間に作業コピーが変わったので止める"
fi
# 検査の間に作業コピーへ書かれたファイルは、jj が拾ってマージに入る。検査が作り直す .mbti のほかは、確かめないまま
# main に入れることになるので止める
# jj diff を先に変数に取る（sh にパイプの途中の失敗を拾う pipefail が無い。jj が落ちたら set -e で止め、空の差分と取り違えない）
written="$(jj diff --from "$merged_at" --to @ --name-only)"
extra="$(printf '%s\n' "$written" | grep -v -e 'pkg\.generated\.mbti$' -e '^$' | tr '\n' ' ')"
if [ -n "$extra" ]; then
  stop written "検査の間に作業コピーへ書かれたファイルがある（.mbti のほか）。確かめていないので main は動かしていない: $extra"
fi
# 検査で .mbti が変わったら、マージのコミットに含める
jj bookmark set main -r @
landed=yes
jj new main
# ほかのプロジェクトのセッションが打つ xcel を、入れた main に揃える
./scripts/install.sh
jj log -r "main" --no-graph -T 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'
