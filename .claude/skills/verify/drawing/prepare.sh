#!/usr/bin/env bash
# covers: none
# 作業のフォルダ（XCEL_VERIFY_DIR、既定 ~/.claude/tmp/xcel-drawing-verify）に、作業コピーを写して release でビルドし、
# make_book.py、make_graph_book.py、make_marker_book.py で work/ に図のブックを作り、空いているポートを port に書く。写した版は version に書く。
#   .claude/skills/verify/drawing/prepare.sh
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-drawing-verify}"
root="$(cd "$(dirname "$0")/../../../.." && pwd)"
mkdir -p "$W/home" "$W/work"
(cd "$root" && jj log -r @ --no-graph -T 'commit_id.short()') > "$W/version"
rsync -a --delete --exclude _build --exclude .jj --exclude .git "$root/" "$W/snap/"
(cd "$W/snap" && mise trust -q . && mise exec -- moon build --target native --release >/dev/null && mise exec -- moon build --target js --release >/dev/null)
python3 -I "$root/.claude/skills/verify/drawing/make_book.py" "$W/work" >/dev/null
python3 -I "$root/.claude/skills/verify/drawing/make_graph_book.py" "$W/work" >/dev/null
python3 -I "$root/.claude/skills/verify/drawing/make_marker_book.py" "$root/.claude/skills/verify/drawing/make_graph_book.py" "$W/work" >/dev/null
python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])' > "$W/port"
echo "prepared dir=$W version=$(cat "$W/version") port=$(cat "$W/port")"
