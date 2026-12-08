#!/bin/bash
# covers: none
# 使い方: XCEL_COMPARE_DIR=<置き場> run.sh <流れ>.js <ブック> <new のポート> <base のポート>
# 同じ流れを 2 つの版（<置き場>/new と <置き場>/base、ブックは <置き場>/bk-<版>/）へ並べて流し、
# <置き場>/out/<流れ>-<版>/obs.json を diff する。node は NODE で変えられる
D=${XCEL_COMPARE_DIR:?XCEL_COMPARE_DIR に置き場を渡す}
NODE=${NODE:-node}
here=$(cd "$(dirname "$0")" && pwd)
flow=$1; book=$2; pn=$3; pb=$4; name=$(basename $flow .js)
mkdir -p $D/out
$NODE $here/$flow new $pn $D/bk-new $book $D/out/$name-new > $D/out/$name-new.log 2>&1 &
a=$!
$NODE $here/$flow base $pb $D/bk-base $book $D/out/$name-base > $D/out/$name-base.log 2>&1 &
b=$!
wait $a $b
cat $D/out/$name-new.log $D/out/$name-base.log
# 観察の無い版と、流れが途中で止まった版は、違いが無いと見分けられないので比べずに止める
for v in base new; do
  o="$D/out/$name-$v/obs.json"
  [ -f "$o" ] || { echo "$v: obs.json が無い（$D/out/$name-$v.log を見る）"; exit 1; }
  jq -e 'any(.[]; .name == "FLOW_ERROR")' "$o" > /dev/null && { echo "$v: 流れが FLOW_ERROR で止まった"; exit 1; }
done
diff <(jq -c '.[]' "$D/out/$name-base/obs.json") <(jq -c '.[]' "$D/out/$name-new/obs.json") && echo "NO DIFF"
