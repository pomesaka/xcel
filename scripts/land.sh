#!/bin/sh
# 担当のセッションから届いた変更を main に入れる（PM が使う）。
#   scripts/land.sh <変更ID>
# 変更とその子孫（担当の作業コピー）を一緒に main の上へ載せ、検査を通してから main を進める。
# WHY -s: -r で載せると、担当の作業コピーが元の親に残り、担当の手元から変更が消える。
set -eu
cd "$(dirname "$0")/.."
rev="$1"
jj rebase -s "roots(main..$rev)" -d main
# WHY: check.sh の moon info が衝突した .mbti を作り直すので、検査だけでは衝突に気づかない。
if [ -n "$(jj log --no-graph -r "main..$rev & conflicts()" -T 'change_id.short()')" ]; then
  echo "land: 載せ直した $rev に衝突がある。解いてから入れる" >&2
  exit 1
fi
jj new "$rev" -m "land-check"
if ! ./scripts/check.sh; then
  jj abandon @
  echo "land: 検査が通らなかったので main は動かしていない" >&2
  exit 1
fi
jj abandon @
jj bookmark set main -r "$rev"
jj new main
jj log -r "main" --no-graph -T 'change_id.short() ++ " " ++ description.first_line() ++ "\n"'
