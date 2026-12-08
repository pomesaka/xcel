#!/bin/bash
# covers: none
# 使い方: mask_log.sh <サーバーのログ>…  → xcel-serve のログの 1 行目にあるトークン入りの URL を #k=<TOKEN> に伏せる。
# サーバーを止める所（lib.js の stop、replay.sh、cap.py）から必ず呼ぶ。無いファイルは飛ばす
for f in "$@"; do
  [ -f "$f" ] && sed -i '' -E 's/#k=[^[:space:]]*/#k=<TOKEN>/g' "$f"
done
exit 0
