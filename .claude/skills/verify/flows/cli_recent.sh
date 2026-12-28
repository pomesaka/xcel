#!/bin/sh
# covers: cmd/xcel/**, cmd/xcel-serve/**, src/core/border.mbt, src/core/style.mbt, src/view/**, src/comment/**, src/calc/**
# CLI と HTTP の入口で、次を確かめる（ブックは make_tbl_book.py で作り直す）。
#   format の --border-color と border_color、保存した <border> の色 / check と fix の unstyled-link /
#   XCEL_PORT 無しでブックのパスからサーバーを見つける / replace / 削除と未解決のコメント（--drop-comments）/
#   表の続き（set の hints、insert-rows、doubled-bottom-border、read --with-format）/ 2 台目の xcel-serve を断る /
#   rename-book / xcel shot と前の shot-<PID> の掃除
# 使い方: .claude/skills/verify/flows/cli_recent.sh <木> <作業フォルダ> <ポート>
#   <木> は release でビルドした木。<ポート> から 3 つ（<ポート>、+1、+2）を使う。起動したサーバーは最後に止める。
#   トークンは ~/.cache/xcel/token（XCEL_TOKEN_FILE で変えられる）。出力にトークンは書かない。
# 出力: PASS/FAIL の行と、最後に ALL PASS か <n> FAILED（FAIL があれば終了コード 1）
set -u
TREE=$1 W=$2 P=$3
HERE=$(cd "$(dirname "$0")" && pwd)
X=$TREE/_build/native/release/build/cmd/xcel/xcel.exe
S=$TREE/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe
WEB=$TREE/_build/js/release/build/web/web.js
TOKF=${XCEL_TOKEN_FILE:-$HOME/.cache/xcel/token}
unset XCEL_PORT
mkdir -p "$W"
cd "$W" || exit 2
FAILS=0
: >"$W/pids"
ok() { echo "PASS $1"; }
ng() { FAILS=$((FAILS + 1)); echo "FAIL $1 got=$(printf '%s' "$2" | head -c 500)"; }
# jq 風の判定: py <JSON> <式>。式は d（読んだ JSON）を使う Python の式
py() { printf '%s' "$1" | python3 -c "import json,sys
try: d=json.load(sys.stdin)
except Exception: d=None
sys.exit(0 if ($2) else 1)" 2>/dev/null; }
start() { # start <ポート> <ブック>  → PID を返す。止める PID は $W/pids に控える（$( ) の中で呼ぶので変数に残らない）
  if lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; then echo "ポート $1 は使われている" >&2; return 1; fi
  (exec env XCEL_PORT="$1" XCEL_WEB_JS="$WEB" "$S" "$2") >"$W/serve-$1.log" 2>&1 &
  pid=$!
  i=0; while [ $i -lt 30 ] && [ "$(lsof -t -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null)" != "$pid" ]; do sleep 0.2; i=$((i + 1)); done
  echo "$pid" >>"$W/pids"
  echo "$pid"
}
T=$(cat "$TOKF")
api() { # api <ポート> <パス> <本文> [ヘッダー]
  if [ $# -ge 4 ]; then
    curl -s -w '\n%{http_code}' -X POST -H "x-xcel-token: $T" -H "$4" -H 'content-type: application/json' --data-binary "$3" "http://127.0.0.1:$1$2"
  else
    curl -s -w '\n%{http_code}' -X POST -H "x-xcel-token: $T" -H 'content-type: application/json' --data-binary "$3" "http://127.0.0.1:$1$2"
  fi
}
version() { curl -s -H "x-xcel-token: $T" "http://127.0.0.1:$1/api/book" | python3 -c 'import json,sys;print(json.load(sys.stdin)["version"])'; }
run() { OUT=$("$X" "$@" 2>"$W/err.txt"); RC=$?; ERR=$(cat "$W/err.txt"); }

for b in a b c; do python3 -I "$HERE/make_tbl_book.py" "$W" "$b" >/dev/null; done
rm -f "$W"/a.xlsx.xcel.json "$W"/b.xlsx.xcel.json "$W"/c.xlsx.xcel.json "$W"/a2.xlsx "$W"/a2.xlsx.xcel.json
cp "$W/a.orig.xlsx" "$W/nosrv.xlsx"
PA=$(start "$P" a.xlsx) || exit 2
start $((P + 1)) b.xlsx >/dev/null || { kill "$PA"; exit 2; }

# --- 1. 罫線の色 ---
run format a.xlsx --sheet S K2:M3 --border all --border-color '#D9D9D9'
[ $RC = 0 ] && py "$OUT" 'len(d["formatted"])==6' && ok "format --border all --border-color" || ng "format --border all --border-color" "$RC $OUT $ERR"
v0=$(version "$P")
for args in "K5 --border-color #D9D9D9" "K5 --border none --border-color #D9D9D9" "K5 --border all --border-colour #D9D9D9" "K5 --border all --border-color D9D9D9" "K5 --border all --border-color red"; do
  # shellcheck disable=SC2086
  run format a.xlsx --sheet S $args
  [ $RC = 1 ] && [ -z "$OUT" ] && py "$ERR" '"error" in d' && ok "format を断る: $args" || ng "format を断る: $args" "$RC $OUT $ERR"
done
[ "$(version "$P")" = "$v0" ] && ok "断った format で版が上がらない" || ng "断った format で版が上がらない" "$v0 $(version "$P")"
R=$(api "$P" /api/format '{"sheet":"S","range":"K6:L7","border":"outside","line":"medium","border_color":"#FF0000"}')
[ "$(echo "$R" | tail -1)" = 200 ] && ok "POST /api/format border_color 200" || ng "POST /api/format border_color 200" "$R"
for body in '{"sheet":"S","range":"K9","border_color":"#FF0000"}' '{"sheet":"S","range":"K9","border":"none","border_color":"#FF0000"}' '{"sheet":"S","range":"K9","border":"all","border_color":"FF0000"}'; do
  R=$(api "$P" /api/format "$body")
  [ "$(echo "$R" | tail -1)" = 400 ] && ok "POST /api/format 400: $body" || ng "POST /api/format 400: $body" "$R"
done
CH=$(curl -s -H "x-xcel-token: $T" "http://127.0.0.1:$P/api/cells?name=S&r=0&c=0")
py "$CH" 'any(e and e[2]=="#D9D9D9" for b in d["borders"] for e in b if e)' && ok "塊の borders に #D9D9D9" || ng "塊の borders に #D9D9D9" "$CH"
run save a.xlsx
unzip -p a.xlsx xl/styles.xml | grep -q '<left style="thin"><color rgb="FFD9D9D9"/></left>' && ok "保存した <border> に <color rgb=\"FFD9D9D9\"/>" || ng "保存した <border> の色" "$(unzip -p a.xlsx xl/styles.xml | grep -o '<borders.*</borders>')"
unzip -p a.xlsx xl/styles.xml | grep -q '<color rgb="FFFF0000"/>' && ok "保存した <border> に FFFF0000" || ng "保存した <border> に FFFF0000" ""

# --- 2. unstyled-link ---
run check a.xlsx --profile report
py "$OUT" 'any(s["rule"]=="unstyled-link" and s["samples"]==["E10","E11"] for s in d["suggestions"])' && ok "check --profile report に unstyled-link（E10、E11。下線のある E12 は出ない）" || ng "check --profile report の unstyled-link" "$OUT"
run fix a.xlsx --sheet S --rule unstyled-link
py "$OUT" '[ (f["at"],f.get("underline"),f.get("color")) for f in d["fixed"]]==[("E10",True,"#0563C1"),("E11",True,None)]' && ok "fix: E10 は下線と #0563C1、色を選んだ E11 は下線だけ" || ng "fix unstyled-link" "$OUT"
run read a.xlsx --sheet S --range E10:E11 --with-format
py "$OUT" 'd["cells"][0]["format"]=={"underline":True,"color":"#0563C1"} and d["cells"][1]["format"]=={"underline":True,"color":"#112233"}' && ok "read --with-format で直した書式" || ng "read --with-format で直した書式" "$OUT"
run check a.xlsx --rule unstyled-link
py "$OUT" 'd["suggestions"]==[]' && ok "fix の後の check に unstyled-link が無い" || ng "fix の後の check" "$OUT"

# --- 3. ブックのパスからサーバーを見つける ---
run read a.xlsx --sheet S --range A1
py "$OUT" 'd["source"]=="server"' && ok "XCEL_PORT 無しの read がサーバーにつながる" || ng "XCEL_PORT 無しの read" "$OUT"
run read nosrv.xlsx --sheet S --range A1
[ $RC = 0 ] && py "$OUT" 'd["source"]=="file"' && ok "サーバーの無いブックの read はファイルを読む" || ng "サーバーの無いブックの read" "$RC $OUT $ERR"
run set nosrv.xlsx --sheet S A1 x
[ $RC = 1 ] && py "$ERR" '"開いている xcel-serve が無い" in d["error"]' && ok "サーバーの無いブックの set は断る" || ng "サーバーの無いブックの set" "$RC $ERR"
OUT=$(XCEL_PORT=$((P + 1)) "$X" set a.xlsx --sheet S A1 x 2>"$W/err.txt"); RC=$?; ERR=$(cat "$W/err.txt")
[ $RC = 1 ] && py "$ERR" '"別のブック" in d["error"]' && ok "XCEL_PORT が別のブックのサーバーなら set を断る" || ng "XCEL_PORT が別のブック" "$RC $OUT $ERR"
OUT=$(XCEL_PORT=$((P + 1)) "$X" read a.xlsx --sheet S --range A1 2>"$W/err.txt"); RC=$?
[ $RC = 0 ] && py "$OUT" 'd["source"]=="file"' && ok "XCEL_PORT が別のブックのサーバーなら read はファイルを読む（文書のとおり）" || ng "XCEL_PORT が別のブックの read" "$RC $OUT"

# --- 4. replace ---
run replace a.xlsx --sheet S H1:H4 apple APPLE --dry-run
[ $RC = 0 ] && py "$OUT" 'd["dry_run"] and d["written"]==[] and [r["at"] for r in d["replaced"]]==["H1","H2"] and [s["at"] for s in d["skipped"]]==["H3"] and d["skipped"][0]["why"]=="formula"' && ok "replace --dry-run が当たり方を返す（H3 の式は skipped）" || ng "replace --dry-run" "$RC $OUT"
run read a.xlsx --sheet S --range H1
py "$OUT" 'd["cells"][0]["value"]=="apple pie"' && ok "--dry-run の後も値は元のまま" || ng "--dry-run の後の値" "$OUT"
v0=$(version "$P")
run replace a.xlsx --sheet S H1:H4 pie crumble
[ $RC = 0 ] && py "$OUT" '{c["at"]:c["text"] for c in d["cells"]}=={"H1":"apple crumble","I1":"13","H3":"apple crumble!"}' && ok "replace で下流（I1 の LEN、H3 の式）が計算し直される" || ng "replace の下流" "$RC $OUT"
[ "$(version "$P")" = $((v0 + 1)) ] && ok "replace は版を 1 つ上げる" || ng "replace の版" "$v0 $(version "$P")"
run replace a.xlsx --sheet S H1:H4 zzz y
[ $RC = 1 ] && py "$OUT" 'd["matched"]==0' && ok "当たらなければ終了コード 1" || ng "当たらない replace" "$RC $OUT"
run replace a.xlsx --sheet S H1:H4 '' y
[ $RC = 1 ] && ok "探す語が空なら断る" || ng "探す語が空" "$RC $OUT $ERR"

# --- 5. 削除と未解決のコメント（シート Two） ---
api "$P" /api/comments '{"sheet":"Two","range":"A2","text":"open"}' >/dev/null
api "$P" /api/comments '{"sheet":"Two","range":"C5","text":"done"}' >/dev/null
run resolve a.xlsx c2
v0=$(version "$P")
for args in "delete-rows a.xlsx --sheet Two 2" "delete-cols a.xlsx --sheet Two A" "delete-cells a.xlsx --sheet Two A2 --shift up"; do
  # shellcheck disable=SC2086
  run $args
  [ $RC = 1 ] && py "$ERR" 'd["open_comments"][0]["id"]=="c1"' && ok "未解決のコメントで断る: $args" || ng "未解決のコメントで断る: $args" "$RC $OUT $ERR"
done
R=$(api "$P" /api/rows/delete '{"sheet":"Two","at":1,"count":1}')
[ "$(echo "$R" | tail -1)" = 409 ] && ok "HTTP の行の削除は 409" || ng "HTTP の行の削除は 409" "$R"
[ "$(version "$P")" = "$v0" ] && ok "断った削除で版が上がらない" || ng "断った削除の版" "$v0 $(version "$P")"
run delete-rows a.xlsx --sheet Two 5
[ $RC = 0 ] && py "$OUT" 'd["comments_removed"]==["c2"]' && ok "解決済みのコメントでは断らずに消す" || ng "解決済みのコメント" "$RC $OUT $ERR"
run delete-rows a.xlsx --sheet Two --drop-comments 2
[ $RC = 0 ] && py "$OUT" 'd["comments_removed"]==["c1"]' && ok "--drop-comments で消す" || ng "--drop-comments" "$RC $OUT $ERR"
R=$(api "$P" /api/rows/insert '{"sheet":"Two","at":0,"count":1,"drop_comments":true}')
[ "$(echo "$R" | tail -1)" = 400 ] && ok "挿入の drop_comments は 400" || ng "挿入の drop_comments" "$R"

# --- 6. 表の続き（b.xlsx） ---
run read b.xlsx --sheet S --range A4 --with-format
py "$OUT" 'd["cells"][0]["format"]["border"]["bottom"]=={"line":"medium"}' && ok "read --with-format が閉じの線を返す" || ng "read --with-format" "$OUT"
run set b.xlsx --sheet S A5 4
py "$OUT" 'd["hints"][0]["range"]=="A5" and d["hints"][0]["above"]=="A4"' && ok "書式のある行のすぐ下の set に hints" || ng "set の hints" "$OUT"
R=$(api $((P + 1)) /api/set '{"sheet":"S","cells":[{"at":"B5","value":"h"}]}' 'x-xcel-client: verify-human')
printf '%s' "$R" | head -1 | grep -q '"hints"' && ng "人の書き込みに hints が無い" "$R" || ok "人の書き込みに hints が無い"
run set b.xlsx --sheet S --cells '{"A5":"","B5":""}'
run insert-rows b.xlsx --sheet S 5
run set b.xlsx --sheet S --cells '{"A5":"4","B5":"delta","C5":"40"}'
py "$OUT" '"hints" not in d' && ok "insert-rows の後の set に hints が無い" || ng "insert-rows の後の hints" "$OUT"
run check b.xlsx --rule doubled-bottom-border
py "$OUT" 'd["suggestions"][0]["at"]=="4:4"' && ok "check --rule doubled-bottom-border が 4:4" || ng "doubled-bottom-border" "$OUT"
run fix b.xlsx --sheet S --rule doubled-bottom-border
run read b.xlsx --sheet S --range A4:A5 --with-format
py "$OUT" 'd["cells"][0]["format"]["border"]["bottom"]=={"line":"thin"} and d["cells"][1]["format"]["border"]["bottom"]=={"line":"medium"}' && ok "fix で元の最後の行の下が細線、足した行が閉じの線" || ng "doubled-bottom-border の fix" "$OUT"

# --- 7. 2 台目の xcel-serve ---
ln -sf b.xlsx "$W/blink.xlsx"
for bk in b.xlsx "$W/b.xlsx" blink.xlsx; do
  (exec env XCEL_PORT=$((P + 2)) XCEL_WEB_JS="$WEB" "$S" "$bk") >"$W/dup.log" 2>&1 &
  dp=$!; sleep 1.5
  if kill -0 $dp 2>/dev/null; then kill $dp; ng "2 台目を断る: $bk" "起動したまま"; else
    wait $dp; drc=$?
    [ $drc = 1 ] && grep -q "ポート $((P + 1))" "$W/dup.log" && ok "2 台目を断る（終了コード 1、使っているポートを出す）: $bk" || ng "2 台目を断る: $bk" "$drc $(tail -1 "$W/dup.log")"
  fi
done

# --- 8. rename-book（a.xlsx にはコメントのファイルがある） ---
run rename-book a.xlsx a2.xlsx
[ $RC = 0 ] && [ -f a2.xlsx ] && [ -f a2.xlsx.xcel.json ] && [ ! -e a.xlsx ] && [ ! -e a.xlsx.xcel.json ] && ok "rename-book で xlsx と .xcel.json が一緒に動く" || ng "rename-book" "$RC $OUT $ERR"
grep -q '"book":"'"$W"'/a2.xlsx"' "$HOME/.cache/xcel/servers/$P" 2>/dev/null || grep -q 'a2.xlsx' "$HOME/.cache/xcel/servers/$P" && ok "サーバーの記録の book が新しいパス" || ng "記録の book" "$(cat "$HOME/.cache/xcel/servers/$P")"
run read a2.xlsx --sheet S --range H1
py "$OUT" 'd["source"]=="server" and d["cells"][0]["value"]=="apple crumble"' && ok "新しいパスの read がサーバーにつながる（保存していない値）" || ng "新しいパスの read" "$OUT"
for n in sub/x.xlsx x.csv A2.XLSX b.xlsx; do
  run rename-book a2.xlsx "$n"
  [ $RC = 1 ] && ok "rename-book を断る: $n" || ng "rename-book を断る: $n" "$RC $OUT $ERR"
done
run save a2.xlsx
py "$OUT" 'd["saved"].endswith("/a2.xlsx")' && ok "rename の後の save は新しい名前に書く" || ng "rename の後の save" "$OUT"

# --- 10. xcel shot と前の shot-<PID> の掃除 ---
D=99991; while kill -0 $D 2>/dev/null; do D=$((D + 1)); done
mkdir -p "$HOME/.cache/xcel/shot-$D/Default" "$HOME/.cache/xcel/shot-$PA"
run shot a2.xlsx --sheet S --range A1:M13 --scale 1 --out "$W/shot.png"
[ $RC = 0 ] && [ -s "$W/shot.png" ] && ok "xcel shot が撮れる" || ng "xcel shot" "$RC $OUT $ERR"
[ ! -e "$HOME/.cache/xcel/shot-$D" ] && ok "PID の死んだ shot-$D を消す" || ng "死んだ shot-<PID> を消す" "$(ls -d "$HOME"/.cache/xcel/shot-* 2>&1)"
[ -d "$HOME/.cache/xcel/shot-$PA" ] && ok "PID の生きている shot-<PID> は残す" || ng "生きている shot-<PID> を残す" ""
rmdir "$HOME/.cache/xcel/shot-$PA" 2>/dev/null

# --- 片付け ---
while read -r pid; do kill "$pid" 2>/dev/null; done <"$W/pids"
if [ $FAILS = 0 ]; then echo "ALL PASS"; exit 0; else echo "$FAILS FAILED"; exit 1; fi
