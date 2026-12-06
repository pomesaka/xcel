#!/usr/bin/env bash
# covers: none
# save_flow.py が写した $XCEL_VERIFY_DIR/saved.xlsx を、保存された値と再計算の値の比べ（calc-compare）と、
# 元の複製を基準にした XSD と部品の整合の検査（scripts/xlsx-validate.py）に通す。件数だけを出す。
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-cells-verify}"
"$W/snap/_build/native/release/build/cmd/calc-compare/calc-compare.exe" "$W/saved.xlsx" | head -5
(cd "$W/snap" && python3 -I scripts/xlsx-validate.py --baseline "$W/orig.xlsx" "$W/saved.xlsx") | jq -c '{errors: (.errors | length), known_errors, warnings: (.warnings | length), xsd_skipped}'
