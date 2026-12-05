#!/bin/sh
# cmd/xcel-serve/theme/ の ui-design の luma のテーマの CSS から、サーバーが画面に埋める theme.mbt を作る。
# テーマを ui-design から写し直したら流す。MoonBit はファイルを取り込めないので、CSS を文字の定数に写す。
set -eu
dir=$(cd "$(dirname "$0")/.." && pwd)/cmd/xcel-serve
{
  echo '///|'
  echo '/// ui-design の luma のテーマ（明と暗）の CSS。theme/ の CSS から scripts/gen-theme.sh が作る。手で直さない。'
  echo 'let theme_css : String ='
  cat "$dir/theme/luma-light.css" "$dir/theme/luma-dark.css" | sed 's/^/  #|/'
} > "$dir/theme.mbt"
