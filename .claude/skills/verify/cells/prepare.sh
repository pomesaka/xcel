#!/usr/bin/env bash
# covers: none
# 作業のフォルダ（XCEL_VERIFY_DIR、既定 ~/.claude/tmp/xcel-cells-verify）に、作業コピーを写して release でビルドし、
# ブックを orig.xlsx と book.xlsx に複製し、空いているポートを port に書く。元のブックは書き換えない。
#   .claude/skills/verify/cells/prepare.sh [book.xlsx]   # 省けば $XCEL_CAPABILITY_XLSX
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-cells-verify}"
src="${1:-${XCEL_CAPABILITY_XLSX:?ブックのパスを渡すか XCEL_CAPABILITY_XLSX を設定する}}"
root="$(cd "$(dirname "$0")/../../../.." && pwd)"
mkdir -p "$W"
(cd "$root" && jj log -r @ --no-graph -T 'commit_id.short()') > "$W/version"
rsync -a --delete --exclude _build --exclude .jj --exclude .git "$root/" "$W/snap/"
(cd "$W/snap" && mise trust -q . && mise exec -- moon build --target native --release >/dev/null && mise exec -- moon build --target js --release >/dev/null)
cp "$src" "$W/orig.xlsx"
cp "$src" "$W/book.xlsx"
python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])' > "$W/port"
echo "prepared dir=$W version=$(cat "$W/version") port=$(cat "$W/port")"
