#!/bin/sh
# マージの前に通す検査。整形、公開インターフェース（.mbti）の更新、native と js の両方でのテスト。
# src/ のパッケージはブラウザ（js）でも動かすので、native だけで通しても足りない。
# .mbti が変わったら、その差分も一緒にコミットする（公開 API の変化をレビューで読むため）。
set -eu
cd "$(dirname "$0")/.."
moon fmt --check
# theme.mbt は theme/ の CSS から作る。CSS だけを直して作り直し忘れたら落とす
before=$(cat cmd/xcel-serve/theme.mbt)
scripts/gen-theme.sh
if [ "$before" != "$(cat cmd/xcel-serve/theme.mbt)" ]; then
  echo "cmd/xcel-serve/theme.mbt が theme/ の CSS と合わない。scripts/gen-theme.sh で作り直した。差分をコミットする" >&2
  exit 1
fi
# 行と列の隠れは Calc::set_hidden だけを通す。Sheet の口を直に呼ぶと、SUBTOTAL と AGGREGATE が古い値のまま残る
direct=$(grep -rn --include='*.mbt' -e '\.set_row_hidden(' -e '\.set_column_hidden(' cmd web | grep -v -e '_test\.mbt:' -e '_wbtest\.mbt:' || true)
if [ -n "$direct" ]; then
  echo "行と列の隠れは Calc::set_hidden を通す（Sheet の口を直に呼んでいる）:" >&2
  echo "$direct" >&2
  exit 1
fi
moon info
moon test --target native
moon test --target js
# 保存したファイルの検査（scripts/xlsx-validate.py）が、壊したブックで落ちることを確かめる
python3 -I scripts/xlsx-validate-selftest.py >/dev/null
