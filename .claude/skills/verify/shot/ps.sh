#!/bin/sh
# covers: cmd/xcel/shot.mbt, cmd/local/local.mbt
# 使い方: ps.sh <木> <ブックのフォルダ> <ポート> <画像の置き場>。撮っている間の ps に Chrome の引数があり、トークンが無く印の id があるか。撮った後に Chrome と ~/.cache/xcel/shot-* が残らないか。
T=$1; W=$2; P=$3; O=$4
X=$T/_build/native/release/build/cmd/xcel/xcel.exe
TK=$(cat ~/.cache/xcel/token)
cd "$W" || exit 2
PSLOG=$O/ps.raw
: > $PSLOG
XCEL_PORT=$P "$X" shot styled.xlsx --scale 4 --out "$O/ps_shot.png" > "$O/ps_shot.out" 2>&1 &
CLI=$!
while kill -0 $CLI 2>/dev/null; do
  ps -axo pid=,ppid=,command= | rg -- '^ *[0-9]+ +[0-9]+ +/Applications/.*--user-data-dir=.*/xcel/shot-' >> $PSLOG
  ls -d ~/.cache/xcel/shot-* >> $O/ps.dirs 2>/dev/null
  sleep 0.05
done
wait $CLI; echo "cli exit=$?"
n=$(wc -l < $PSLOG | tr -d ' ')
echo "ps lines seen while shooting: $n"
if rg -q -F -- "$TK" $PSLOG; then echo "NG token appears in ps"; else echo "OK token absent from ps"; fi
if rg -q -- '/shot#t=[0-9a-f]{32}' $PSLOG; then echo "OK ticket id in ps"; else echo "NG no ticket id in ps"; fi
echo "profile dirs seen: $(sort -u $O/ps.dirs 2>/dev/null | sed "s#$HOME#~#" | tr '\n' ' ')"
sleep 1
left=$(ps -axo pid=,command= | rg -c -- '^ *[0-9]+ +/Applications/.*--user-data-dir=.*/xcel/shot-')
echo "chrome processes left after: ${left:-0}"
echo "shot dirs left: $(ls -d ~/.cache/xcel/shot-* 2>/dev/null | wc -l | tr -d ' ')"
# 引数の形（トークンは無いことを上で確かめた。id は伏せる）
head -1 $PSLOG | sed -E 's/t=[0-9a-f]{32}/t=<ID>/; s#'"$HOME"'#~#g' | cut -c1-400
echo "distinct chrome pids: $(awk '{print $1}' $PSLOG | sort -u | wc -l | tr -d ' ')"
rm -f $PSLOG $O/ps.dirs
