#!/bin/bash
# covers: none
# 使い方: XCEL_COMPARE_DIR=<置き場> serve.sh <版> <ポート> <ブックのフォルダ> <ブック>
# 版の木のサーバーを HOME=<置き場>/home-<版> で起こし（トークンが版ごとに分かれ、手元の ~/.cache/xcel/token に触らない）、
# 聞き始めたら PID を出す。ログは <ブックのフォルダ>/serve-<ポート>.log（1 行目はトークン入りの URL なので cat しない）
D=${XCEL_COMPARE_DIR:?XCEL_COMPARE_DIR に置き場を渡す}
v=$1; port=$2; dir=$3; book=$4
if lsof -t -nP -iTCP:$port -sTCP:LISTEN >/dev/null; then echo "port busy"; exit 1; fi
(cd "$dir" && exec env HOME=$D/home-$v XCEL_PORT=$port XCEL_WEB_JS=$D/$v/_build/js/release/build/web/web.js $D/$v/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe "$book") > "$dir/serve-$port.log" 2>&1 &
pid=$!
for i in $(seq 1 100); do
  if [ "$(lsof -t -nP -iTCP:$port -sTCP:LISTEN)" = "$pid" ]; then echo $pid; exit 0; fi
  if ! kill -0 $pid 2>/dev/null; then echo "died"; tail -n +2 "$dir/serve-$port.log"; exit 1; fi
  sleep 0.1
done
echo "timeout $pid"; exit 1
