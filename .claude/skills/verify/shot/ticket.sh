#!/bin/sh
# covers: cmd/xcel-serve/shot.mbt, cmd/xcel-serve/main.mbt, cmd/xcel-serve/token.mbt, src/view/route.mbt, src/view/shot.mbt
# 使い方: ticket.sh <ポート>。styled.xlsx（シート S）を開いた xcel-serve で、撮影の印で通る口と 401 の口を見る。
P=$1; B=http://127.0.0.1:$P
TK=$(cat ~/.cache/xcel/token); TMPB=$(mktemp)
ng=0
code() { curl -s -o $TMPB -w '%{http_code}' "$@"; }
expect() { # want label curl-args
  w=$1; l=$2; shift 2; c=$(code "$@"); r=OK; [ "$c" = "$w" ] || { r=NG; ng=1; }
  echo "$r $l -> $c (want $w) $(head -c 160 $TMPB | sed 's/"png":"[^"]*"/"png":"<b64>"/')"
}
new_id() { curl -s -H "x-xcel-token: $TK" -H 'content-type: application/json' --data-binary '{"sheet":"S","range":"A1:B2","scale":1}' $B/api/shot | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])'; }
ID=$(new_id); H="x-xcel-token: $ID"
echo "id length ${#ID}"
expect 200 "id spec" -H "$H" $B/api/shot/spec
expect 200 "id sheet S" -H "$H" "$B/api/sheet?name=S"
expect 200 "id cells S" -H "$H" "$B/api/cells?name=S&r=0&c=0"
expect 401 "id sheet other name" -H "$H" "$B/api/sheet?name=Other"
expect 401 "id sheet no name" -H "$H" "$B/api/sheet"
expect 401 "id cells other" -H "$H" "$B/api/cells?name=s&r=0&c=0"
expect 401 "id book" -H "$H" $B/api/book
expect 401 "id cell" -H "$H" "$B/api/cell?name=S&at=A1"
expect 401 "id set" -H "$H" -H 'content-type: application/json' --data-binary '{"sheet":"S","cells":[{"at":"Z99","value":"x"}]}' $B/api/set
expect 401 "id events" -m 2 -H "$H" $B/api/events
expect 401 "id events ?k=" -m 2 "$B/api/events?k=$ID"
expect 401 "id shot start" -H "$H" -H 'content-type: application/json' --data-binary '{"scale":1}' $B/api/shot
expect 401 "id shot result" -H "$H" "$B/api/shot/result?id=$ID"
expect 401 "token spec" -H "x-xcel-token: $TK" $B/api/shot/spec
expect 401 "token done" -H "x-xcel-token: $TK" -H 'content-type: application/json' --data-binary '{"error":"x"}' $B/api/shot/done
expect 200 "token result pending" -H "x-xcel-token: $TK" "$B/api/shot/result?id=$ID"
expect 401 "no credential spec" $B/api/shot/spec
expect 200 "shot page html (no token)" $B/shot
expect 200 "id done" -H "$H" -H 'content-type: application/json' --data-binary '{"error":"test done"}' $B/api/shot/done
expect 401 "id done twice" -H "$H" -H 'content-type: application/json' --data-binary '{"error":"again"}' $B/api/shot/done
expect 401 "id spec after done" -H "$H" $B/api/shot/spec
expect 401 "id sheet after done" -H "$H" "$B/api/sheet?name=S"
expect 401 "id cells after done" -H "$H" "$B/api/cells?name=S&r=0&c=0"
expect 200 "token result finished" -H "x-xcel-token: $TK" "$B/api/shot/result?id=$ID"
expect 200 "token result gone" -H "x-xcel-token: $TK" "$B/api/shot/result?id=$ID"
# 壊し: 読めない done の本文、空の id、知らない id
ID2=$(new_id); H2="x-xcel-token: $ID2"
expect 400 "id done bad json" -H "$H2" -H 'content-type: application/json' --data-binary 'nope' $B/api/shot/done
expect 200 "token result after bad done" -H "x-xcel-token: $TK" "$B/api/shot/result?id=$ID2"
expect 401 "empty id header" -H "x-xcel-token: " $B/api/shot/spec
expect 401 "unknown id" -H "x-xcel-token: 0123456789abcdef0123456789abcdef" $B/api/shot/spec
expect 400 "start bad json" -H "x-xcel-token: $TK" --data-binary 'x' $B/api/shot
expect 400 "start scale 9" -H "x-xcel-token: $TK" --data-binary '{"scale":9}' $B/api/shot
rm -f $TMPB
exit $ng
