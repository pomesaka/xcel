---
name: verify
description: xcel の画面の試作（cmd/xcel-serve と web/）を起動し、ブラウザで開いて確かめる手順。
---

# 画面の試作を動かして確かめる

xlsx の読み込みが入るまでは、サーバーは手で組み立てた 1,200 行 × 700 列の WBS に似たブックを返す。

## 起動

```sh
moon build --target js --release       # web/ → _build/js/release/build/web/web.js
moon build --target native --release
XCEL_PORT=4861 ./_build/native/release/build/cmd/xcel-serve/xcel-serve.exe > ~/.claude/tmp/xcel-serve.log 2>&1 &
echo $!                                 # 止めるときはこの PID だけを kill する
```

- 既定のポートは 4848。確かめでは別のポート（4861 など）を使う
- 1 行目に `http://127.0.0.1:<port>/#k=<トークン>` が出る。トークンは `~/.cache/xcel/token` にある。会話、ファイル、ログに書き写さない
- `XCEL_DEMO_DENSE=1` で全部のセルに文字を入れる（いちばん重い場合）。`XCEL_DEMO_ROWS`、`XCEL_DEMO_COLS` で大きさを変える

## 確かめること

- API: トークン無しは 401、Host か Origin が違えば 403、`GET /api/sheet` は 200
- SSE: `curl -N "http://127.0.0.1:<port>/api/events?k=<トークン>"` をつないだまま、`curl -X POST -H "x-xcel-token: <トークン>" "http://127.0.0.1:<port>/api/set?at=B3&v=abc"` を送ると `event: change` が届き、開いている画面のセルが変わる
- 画面: `playwright-cli -s=xcel open <URL>` で開き、`resize 1440 900`。固定した行と列、列の幅、行の高さが描かれているかを screenshot で見る
- 速さ: スクロールしながら `window.__xcel.draws`（1 回の描画の ms）と requestAnimationFrame の間隔を集める。読み込みの時間は `window.__xcel` の `fetch_ms`、`parse_ms`、`build_ms`、`first_paint_ms`
