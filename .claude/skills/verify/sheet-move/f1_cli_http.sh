#!/bin/bash
# covers: cmd/xcel/remote.mbt, cmd/xcel/command.mbt, cmd/xcel-serve/sheets.mbt, src/view/sheets.mbt, src/view/change_event.mbt, src/core/sheets.mbt, src/calc/edits.mbt, src/calc/name_readers.mbt, src/formula/sheets.mbt, src/formula/infotext.mbt, src/formula/aggregate.mbt
# シートの並べ替えの CLI と HTTP（正常、断り、同じ位置、0 と 1 の数え方）、3D 参照と SHEET の値、base の書き込み、SSE。
# 使い方: f1_cli_http.sh <ビルドした木> <ブックのフォルダ（make_move_sheet_book.py の ms.xlsx を作り直した直後）> <ポート>
# サーバーは ms.xlsx を開いて動いていること。出力は判定の行（OK/NG）と要所の JSON。
set -u
TREE=$1; DIR=$2; PORT=$3
X=$TREE/_build/native/release/build/cmd/xcel/xcel.exe
TOK=$(cat "${XCEL_TOKEN_FILE:-$HOME/.cache/xcel/token}")
B="http://127.0.0.1:$PORT"
cd "$DIR"
TMPD=$(mktemp -d)
fail=0
ok() { if [ "$1" = "$2" ]; then echo "OK   $3 ($1)"; else echo "NG   $3: got [$1] want [$2]"; fail=1; fi; }
x() { XCEL_PORT=$PORT "$X" "$@" > $TMPD/out 2> $TMPD/err; echo $?; }
post() { curl -s -o $TMPD/http -w '%{http_code}' -X POST -H "x-xcel-token: $TOK" -H 'content-type: application/json' --data-binary "$2" "$B$1"; }
ver() { curl -s -H "x-xcel-token: $TOK" "$B/api/book" | jq -r .version; }
order() { curl -s -H "x-xcel-token: $TOK" "$B/api/book" | jq -c '[.sheets[] | if type=="object" then .name else . end]'; }
# Sheet1 の A1..A8 の表示の文字（塊の 1 列目）
vals() { curl -s -H "x-xcel-token: $TOK" "$B/api/cells?name=Sheet1&r=0&c=0" | jq -c '[.cells[] | select(.[1]==0 and .[0] < 8) | .[2]]' 2>/dev/null; }

# SSE を聞く
curl -s -N "$B/api/events?k=$TOK" > "$DIR/sse.txt" & SSE=$!
sleep 0.5

echo "--- 初め"; order; vals
v0=$(ver)
read0=$v0

echo "--- 1. CLI: Sheet5 を 1 番目へ（1 から数える）"
rc=$(x move-sheet ms.xlsx Sheet5 1); ok "$rc" 0 "exit"
jq -c '{version,op,sheet,from_index,to_index,sheets,changed,same_rows}' $TMPD/out
ok "$(jq -c '[.op,.from_index,.to_index]' $TMPD/out)" '["move",4,0]' "from_index と to_index は 0 から"
ok "$(jq -r 'has("same_rows")' $TMPD/out)" false "返事に same_rows が無い"
ok "$(jq -r .undoable $TMPD/out)" false "Tot の端 Sheet5 を Sheet3 の前へ動かして書き換えたので undoable は偽"
ok "$(ver)" "$((v0+1))" "版が 1 上がる"
order; vals
# Sheet5 が先頭: SHEET(Sheet5!A1)=1、SHEET()=2、3D は変わらない（Sheet2:Sheet4 の間に動きなし）
ok "$(vals)" '["9","15","2","7","1","3","7","90"]' "SHEET() 2、SHEET(Sheet5) 1、間の Sheet5 が抜けて A2 15、Tot の端 Sheet5 が Sheet3 を越えて Sheet3:Sheet4 で 7"

echo "--- 2. CLI: 同じ位置は何もしない"
v=$(ver)
rc=$(x move-sheet ms.xlsx Sheet5 1); ok "$rc" 0 "exit"
jq -c '{version,op,from_index,to_index,changed,undoable}' $TMPD/out
ok "$(ver)" "$v" "版は上がらない"
ok "$(jq -r .undoable $TMPD/out)" false "同じ位置の undoable は偽"

echo "--- 3. CLI の使い方の誤り"
for a in 0 -1 1.5 abc; do
  rc=$(x move-sheet ms.xlsx Sheet5 "$a"); ok "$rc" 1 "位置 $a"
  echo "     stderr: $(head -c 200 $TMPD/err) stdout: $(head -c 80 $TMPD/out)"
done
rc=$(x move-sheet ms.xlsx Sheet5); ok "$rc" 1 "引数が足りない"; echo "     $(head -c 200 $TMPD/err)"
rc=$(x move-sheet ms.xlsx Sheet5 1 2); ok "$rc" 1 "引数が多い"; echo "     $(head -c 200 $TMPD/err)"
rc=$(x move-sheet ms.xlsx Sheet5 8); ok "$rc" 1 "並びの外 8（7 枚）"; echo "     $(head -c 200 $TMPD/err)"
rc=$(x move-sheet ms.xlsx NoSuch 1); ok "$rc" 1 "無いシート"; echo "     $(head -c 200 $TMPD/err)"
rc=$(x move-sheet ms.xlsx Sheet5 7); ok "$rc" 0 "最後 7 は通る"; jq -c '{from_index,to_index,sheets}' $TMPD/out
ok "$(ver)" "$((v+1))" "誤りは版を上げない（最後の 1 回だけ上がる）"
rc=$(x move-sheet ms.xlsx sheet5 1); ok "$rc" 0 "大文字小文字の違うシート名 sheet5"; jq -c '{sheet,from_index,to_index}' $TMPD/out

echo "--- 4. HTTP"
order
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":4}'); ok "$c" 200 "to 4 で元の位置へ（0 から数える）"; jq -c '{op,from_index,to_index,sheets}' $TMPD/http
ok "$(order)" '["Sheet1","Sheet2","Sheet3","Sheet4","Sheet5","Sheet6","Hid"]' "元の並び"
vals
ok "$(vals)" '["9","20","1","7","5","3","7","90"]' "元の値（Tot は Sheet3:Sheet4 のまま 7）"
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":7}'); ok "$c" 400 "to 7 は範囲外"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":-1}'); ok "$c" 400 "to -1"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":1.5}'); ok "$c" 400 "to 1.5"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":"1"}'); ok "$c" 400 "to が文字"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Sheet5"}'); ok "$c" 400 "to が無い"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Nope","to":0}'); ok "$c" 404 "無いシート"; cat $TMPD/http; echo
c=$(post /api/sheets/move '{"sheet":"Hid","to":0}'); ok "$c" 200 "Hid を先頭へ（どの範囲にも掛からない）"
ok "$(jq -r .undoable $TMPD/http)" true "書き換えない並べ替えの undoable は真"; jq -c '{changed}' $TMPD/http
c=$(post /api/sheets/move '{"sheet":"Hid","to":6}'); ok "$(jq -r .undoable $TMPD/http)" true "戻す並べ替えも真"
v=$(ver)
c=$(post /api/sheets/move '{"sheet":"Sheet5","to":4}'); ok "$c" 200 "同じ位置"; jq -c '{version,from_index,to_index}' $TMPD/http
ok "$(ver)" "$v" "同じ位置は版を上げない"

echo "--- 5. 3D 参照: 間を出す、外を入れる、端を入れ替える"
# 間の Sheet3 を外（末尾）へ: Sheet2:Sheet4 = 2+4 = 6、Sheet2:Sheet6 = 2+4+5+6 = 17、Tot Sheet3:Sheet5 は端が動いた
c=$(post /api/sheets/move '{"sheet":"Sheet3","to":6}'); ok "$c" 200 "Sheet3 を末尾へ"; jq -c '{sheets,changed,undoable}' $TMPD/http
ok "$(jq -r .undoable $TMPD/http)" false "Tot の端 Sheet3 が Sheet4 を越えたので偽"
ok "$(vals)" '["6","17","1","7","4","2","4","60"]' "間を出すと減る（A1 6、A2 17、A6 2）。Tot の端 Sheet3 が Sheet4 を越えて Sheet4:Sheet4 で 4"
curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=A7" | jq -c .input
curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=A1" | jq -c .input
# 戻す
post /api/sheets/move '{"sheet":"Sheet3","to":2}' > /dev/null
ok "$(vals)" '["9","20","1","7","5","3","4","90"]' "戻すと元の値（Tot は Sheet4 だけのまま 4）"
# 外の Sheet6 を間（Sheet2 の後ろ = 位置 2）へ: Sheet2:Sheet4 = 2+6+3+4 = 15、SHEETS(Sheet2:Sheet4)=4
c=$(post /api/sheets/move '{"sheet":"Sheet6","to":2}'); ok "$c" 200 "Sheet6 を間へ"; jq -c '{sheets,changed,undoable}' $TMPD/http
ok "$(jq -r .undoable $TMPD/http)" true "端を越えない並べ替えは真"
ok "$(vals)" '["15","8","1","7","6","4","4","150"]' "外を間へ入れると増える（A1 15、A6 4、A8 下流 150）。A2 Sheet2:Sheet6 は 2 枚だけで 8"
post /api/sheets/move '{"sheet":"Sheet6","to":5}' > /dev/null
ok "$(order)" '["Sheet1","Sheet2","Sheet3","Sheet4","Sheet5","Sheet6","Hid"]' "戻した"
# 端の入れ替え: Sheet2 を Sheet6 の後ろ（位置 5）へ → Sheet2:Sheet6 は Sheet3:Sheet6、Sheet2:Sheet4 は Sheet3:Sheet4
c=$(post /api/sheets/move '{"sheet":"Sheet2","to":5}'); ok "$c" 200 "Sheet2 を Sheet6 の後ろへ"; jq -c '{sheets,changed,undoable}' $TMPD/http
ok "$(jq -r .undoable $TMPD/http)" false "端を入れ替えたので偽"
for a in A1 A2 A6; do echo "  $a $(curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=$a" | jq -c .input)"; done
ok "$(curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=A2" | jq -r .input)" '=SUM(Sheet3:Sheet6!A1)' "端を隣に替える"
ok "$(curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=A1" | jq -r .input)" '=SUM(Sheet3:Sheet4!A1)' "Sheet2:Sheet4 も Sheet3:Sheet4"
ok "$(vals)" '["7","18","1","7","4","2","4","70"]' "端を替えた後の値"
# 戻す（Sheet2 を位置 1 へ）: 端は Sheet3 のまま（Excel も戻さない）
post /api/sheets/move '{"sheet":"Sheet2","to":1}' > /dev/null
for a in A1 A2; do echo "  戻した後 $a $(curl -s -H "x-xcel-token: $TOK" "$B/api/cell?name=Sheet1&at=$a" | jq -c .input)"; done
vals

echo "--- 6. base の書き込み（並べ替えの前に読んだ版）"
vb=$(ver)
post /api/sheets/move '{"sheet":"Sheet4","to":6}' > /dev/null
c=$(post /api/set "{\"sheet\":\"Sheet2\",\"cells\":[{\"at\":\"B1\",\"value\":\"7\"}],\"base\":$vb}"); ok "$c" 200 "並べ替えの前の base の set が通る"; head -c 200 $TMPD/http; echo
c=$(post /api/sheets/move "{\"sheet\":\"Sheet4\",\"to\":3,\"base\":$vb}"); echo "  古い base の move: $c $(head -c 200 $TMPD/http)"
order
# 行の挿入の後の古い base の move（シートの並べ替えは番地をずらさないが、ほかの番地のずれる編集の後の古い base はどうなるか）
vb=$(ver)
post /api/rows/insert '{"sheet":"Sheet2","at":5,"count":1}' > /dev/null
c=$(post /api/sheets/move "{\"sheet\":\"Sheet4\",\"to\":4,\"base\":$vb}"); echo "  行の挿入の後の古い base の move: $c $(head -c 200 $TMPD/http)"
order

sleep 0.5
kill $SSE
echo "--- SSE"
grep -c '^event: sheets' "$DIR/sse.txt"
grep -A1 '^event: sheets' "$DIR/sse.txt" | grep '^data' | head -2
grep -A1 '^event: sheets' "$DIR/sse.txt" | grep '^data' | grep -c same_rows || true
echo "undoable の無い event: $(grep -A1 '^event: sheets' "$DIR/sse.txt" | grep '^data' | grep -vc '"undoable":' || true)"
rm -rf "$TMPD"
exit $fail
