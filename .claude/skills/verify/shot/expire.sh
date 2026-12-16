#!/bin/sh
# covers: cmd/xcel/shot.mbt, cmd/xcel-serve/shot.mbt
# 使い方: expire.sh <木> <ブックのフォルダ> <ポート> <置き場>。結果を返さない Chrome で 30 秒の待ちの上限と後片付け、印の 60 秒の期限を見る。
T=$1; W=$2; P=$3; O=$4; F=$(dirname "$0")
X=$T/_build/native/release/build/cmd/xcel/xcel.exe
TK=$(cat ~/.cache/xcel/token); B=http://127.0.0.1:$P
cd "$W" || exit 2
ID=$(curl -s -H "x-xcel-token: $TK" --data-binary '{"sheet":"S","scale":1}' $B/api/shot | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')
t0=$(date +%s)
FAKE_PIDFILE=$O/fake.pid XCEL_CHROME=$F/fakechrome.sh XCEL_PORT=$P "$X" shot styled.xlsx --out "$O/r_timeout.png"; echo "timeout case exit=$? secs=$(( $(date +%s) - t0 ))"
FP=$(cat $O/fake.pid); if kill -0 $FP 2>/dev/null; then echo "NG fake chrome $FP still alive"; kill $FP; else echo "OK fake chrome stopped"; fi
echo "shot dirs left: $(ls -d ~/.cache/xcel/shot-* 2>/dev/null | wc -l | tr -d ' ')"
c=$(curl -s -o /dev/null -w '%{http_code}' -H "x-xcel-token: $ID" $B/api/shot/spec); echo "id spec at $(( $(date +%s) - t0 ))s -> $c (want 200)"
while [ $(( $(date +%s) - t0 )) -lt 62 ]; do sleep 1; done
c=$(curl -s -o /dev/null -w '%{http_code}' -H "x-xcel-token: $ID" $B/api/shot/spec); echo "id spec at $(( $(date +%s) - t0 ))s -> $c (want 401)"
c=$(curl -s -o /dev/null -w '%{http_code}' -H "x-xcel-token: $ID" "$B/api/sheet?name=S"); echo "id sheet at 62s -> $c (want 401)"
rm -f $O/fake.pid
