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
# オートフィルターも Calc::set_auto_filter だけを通す（フィルターの範囲で、隠れた行の数え方が変わる）
direct=$(grep -rn --include='*.mbt' -e '\.set_row_hidden(' -e '\.set_column_hidden(' -e '\.set_auto_filter(' cmd web | grep -v -e '_test\.mbt:' -e '_wbtest\.mbt:' -e 'calc\.set_auto_filter(' || true)
if [ -n "$direct" ]; then
  echo "行と列の隠れとオートフィルターは Calc::set_hidden と Calc::set_auto_filter を通す（Sheet の口を直に呼んでいる）:" >&2
  echo "$direct" >&2
  exit 1
fi
moon info
# 警告は直してから入れる。予約語の名前や古い API の警告が溜まると、新しい警告が埋もれて読まれなくなる
moon check --target native --deny-warn
moon check --target js --deny-warn
moon test --target native
moon test --target js
# 保存したファイルの検査（scripts/xlsx-validate.py）が、壊したブックで落ちることを確かめる
python3 -I scripts/xlsx-validate-selftest.py >/dev/null
