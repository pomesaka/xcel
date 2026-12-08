#!/bin/sh
# 担当のセッションから届いた変更を main に入れる（PM が使う）。
#   scripts/land.sh <変更ID>
# main と変更をつなぐマージのコミットを作り、衝突が無く検査が通れば main をそこへ進める。
# WHY マージ: 担当の変更を載せ直す（rebase）と、担当の作業コピーが書き換わって stale になり、
# 担当がファイルを書いている最中だと、同じ変更が2つに分かれる（divergent）。マージなら担当のコミットを書き換えない。
set -eu
cd "$(dirname "$0")/.."
# 既定のワークスペース（.git のある場所）では動かさない。jj を打つと git の HEAD が動き、ほかのワークスペースの作業コピーの親が
# 付け替わる。PM 用のワークスペースへの cd を打ち間違えて、ここで取り込みを始めたことがある（2026-12-07）
if [ -e .git ]; then
  echo "land: 既定のワークスペースでは動かさない。PM 用のワークスペース（pm-land）の scripts/land.sh を打つ" >&2
  exit 1
fi
# 作業コピー（@）に変更があれば止める。jj new は、作業コピーの変更を main から外れたコミットに置き去りにし、
# 取り込みの後で気づけない（書きかけの文書も、壊れた作業コピーも）
if [ -n "$(jj diff -r @ --name-only)" ]; then
  echo "land: 作業コピー（@）に変更がある。jj new が main の外に置き去りにするので止める（jj diff -r @ で見る）" >&2
  jj diff -r @ --stat >&2
  exit 1
fi
rev="$1"
if [ -z "$(jj log --no-graph -r "main..$rev" -T 'change_id.short()')" ]; then
  echo "land: $rev はもう main に入っている" >&2
  exit 1
fi
desc="$(jj log --no-graph -r "$rev" -T 'description.first_line()')"
jj new main "$rev" -m "merge: $desc"
# マージを作った後に止めるときは、ここを通す。マージを捨て、作業コピーを main に戻す。abandon だけだと @ が
# main と rev を親にする空のマージに残り、作業コピーに rev のファイルが残る。rev が land.sh 自体を 0 バイトに
# していれば、打ち直しは空のスクリプトを走らせ、何もせずに exit 0 で終わる
stop() {
  jj abandon @ >&2
  jj new main >&2
  echo "land: $1" >&2
  exit 1
}
# 取り込む変更が、main で中身のあったファイルを 0 バイトにしていれば止める。エージェントの書き出しの誤りで
# 全ファイルが 0 バイトになった作業コピーがあった（2026-12-08）。それがコミットされて届くと、空の check.sh は
# 何も確かめずに通る。変えたファイル（M）だけを見る。足した空のファイルと消したファイルは止めない。
# 名前を変えて空にしたファイルは、jj が D と A の 2 行に分けるので拾わない（書き出しの誤りは名前を変えない）
# 意図して空にするファイルの逃げ道は置かない。要らなくなったファイルは空にせずに消す（消すのは D で、ここで止まらない）
main_copy="$(mktemp "${TMPDIR:-/tmp}/land-main.XXXXXX")"
trap 'rm -f "$main_copy"' EXIT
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
  stop "$rev は、中身のあったファイルを 0 バイトにする。壊れた作業コピーから来たとみて止める:$emptied"
fi
# 生成物の .mbti だけの衝突は、moon info で作り直して解く。
if [ "$(jj log --no-graph -r @ -T 'conflict')" = "true" ] && ! jj resolve --list | grep -v 'pkg.generated.mbti' | grep -q .; then
  moon info
fi
# WHY: check.sh の moon info が衝突した .mbti を作り直すので、検査だけでは衝突に気づかない。先に見る。
if [ "$(jj log --no-graph -r @ -T 'conflict')" = "true" ]; then
  stop "$rev は main と衝突する。担当に main の上で直してもらう"
fi
if ! ./scripts/check.sh; then
  stop "検査が通らなかったので main は動かしていない"
fi
# 入口から動かす検査。release のビルドが要り数秒ずつかかるので、check.sh でなくここで、関わる変更のときだけ回す。
changed() { [ -n "$(jj diff --name-only --from main --to @ -- "$@")" ]; }
if changed src/xlsx src/core src/url cmd/xcel-serve cmd/xcel; then
  moon build --target native --release >/dev/null
fi
# xlsx の書き出しかサーバーを変えたときは、編集の種類ごとに保存したファイルを ECMA-376 の XSD と部品の整合で確かめる
if changed src/xlsx src/core cmd/xcel-serve; then
  if ! scripts/save-validate.sh >"${TMPDIR:-/tmp}/land-save-validate.log" 2>&1; then
    grep -v '"errors":\[\],' "${TMPDIR:-/tmp}/land-save-validate.log" >&2 || true
    stop "保存したファイルの検査（scripts/save-validate.sh）が通らなかったので main は動かしていない"
  fi
fi
# CLI かサーバーか、両方が URL を逃がすのに使う src/url を変えたときは、コメントのチャネルを偽の Claude Code で端から端まで確かめる
if changed src/url cmd/xcel cmd/xcel-serve; then
  if ! python3 -I scripts/channel-e2e.py >&2; then
    stop "チャネルの確かめ（scripts/channel-e2e.py）が通らなかったので main は動かしていない"
  fi
fi
# 検査で .mbti が変わったら、マージのコミットに含める
jj bookmark set main -r @
jj new main
# ほかのプロジェクトのセッションが打つ xcel を、入れた main に揃える
./scripts/install.sh
jj log -r "main" --no-graph -T 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'
