---
name: verify
description: xcel の画面（cmd/xcel-serve と web/）を起動し、ブラウザで開いて確かめる手順。
---

# 画面を動かして確かめる

`xcel-serve <book.xlsx>` で実際のブックを、`xcel-serve --demo` で手で組み立てた 1,200 行 × 700 列の WBS に似たブックを開く。

## 起動

```sh
moon build --target js --release       # web/ → _build/js/release/build/web/web.js
moon build --target native --release
XCEL_PORT=4861 ./_build/native/release/build/cmd/xcel-serve/xcel-serve.exe --demo > ~/.claude/tmp/xcel-serve.log 2>&1 &
echo $!                                 # 止めるときはこの PID だけを kill する
```

- 既定のポートは 4848。確かめでは別のポート（4861 など）を使う
- 1 行目に `http://127.0.0.1:<port>/#k=<トークン>` が出る。トークンは `~/.cache/xcel/token` にある。会話、ファイル、ログに書き写さない。2 行目は `open_ms`（読み込み）と `recalc_ms`（開いたときの再計算）
- `XCEL_TODAY=yyyy-mm-dd` で TODAY() の日を決める。無ければ手元の日付
- `--demo` の大きさは `XCEL_DEMO_ROWS`、`XCEL_DEMO_COLS`。`XCEL_DEMO_DENSE=1` で全部のセルに文字を入れる（いちばん重い場合。このときガントの塗りは条件付き書式でなくセルの書式）
- 能力の確かめのブックは `XCEL_CAPABILITY_XLSX` のパスで開く。取引先の資料なので、スクリーンショットはスクラッチの場所に置き、見た後に消す。値、シート名、人の名前を報告やコミットに写さない
- サーバーは `GET /app.js` のたびに、起動したフォルダからの相対パス `_build/js/release/build/web/web.js`（`XCEL_WEB_JS` で変えられる）を読み直す。リポジトリの直下で起動する
- 同じ作業コピーで別のセッションが `moon build` すると、動いているサーバーが返す `app.js` と、次に起動するバイナリが入れ替わる。版を止めて確かめるときは、作業コピーをスクラッチへ写してそこでビルドし、そのフォルダで起動する

```sh
jj log -r @ --no-graph -T 'commit_id.short()'      # 写す版を控える
rsync -a --delete --exclude _build --exclude .jj --exclude .git ./ <スクラッチ>/snap/
cd <スクラッチ>/snap && moon build --target js --release && moon build --target native --release
```

## 状態の確認

操作の前と、思わぬ結果が出た後に見る。

```sh
ps -o pid=,lstart=,command= -p <PID>                # 自分が起動したサーバーが動いている。lstart がビルドより後か
lsof -nP -iTCP:<port> -sTCP:LISTEN                  # ポートを持つのがその PID
stat -f '%Sm %N' _build/native/release/build/cmd/xcel-serve/xcel-serve.exe _build/js/release/build/web/web.js   # 起動の後に作り直されていないか
curl -s -o /dev/null -w '%{http_code}\n' -H "x-xcel-token: $(cat ~/.cache/xcel/token)" http://127.0.0.1:<port>/api/book   # 200
```

## 確かめること

- API: トークン無しは 401、Host か Origin が違えば 403。`GET /api/book`（ファイル名とシート）、`GET /api/sheet?name=S`（形。無いシートは 404）、`GET /api/cells?name=S&r=0&c=0`（塊。負の番号は 400）
- 書き込みと SSE: `curl -N "http://127.0.0.1:<port>/api/events?k=<トークン>"` をつないだまま、`curl -X POST -H "x-xcel-token: <トークン>" -H 'content-type: application/json' --data-binary '{"sheet":"WBS","cells":[{"at":"B3","value":"abc"}]}' http://127.0.0.1:<port>/api/set` を送ると、返事と同じ JSON の `event: change` が届き、`version` が 1 増える。本文の形と断る場合は `docs/agent-guide.md` の「書く」と `cmd/xcel-serve/edit.mbt` の `parse_set_request` にある。開いている画面は、どのシートの change でも今のシートの見える塊を取り直す（条件付き書式は別のシートのセルを読むことがある）。SSE をつなぎ直したときも取り直す
- CLI の書き込み: ファイルから開いたサーバー（`--demo` は断る）に、`XCEL_PORT=<port> ./_build/native/release/build/cmd/xcel/xcel.exe set <同じブック> A1 =1+2`。開いている画面のセルが変わる。別のブックのパスか、サーバーを止めてから打つと、終了コード 1 と `{"error"}`
- 人の変更: 画面でセルを直すと `xcel changes <ブック>` に `before` と `after` が出る。`xcel set` で書いたセルは出ない。画面で書いて元に戻したセルも出ない
- 切れた SSE: SSE を 2 本つなぎ、1 本の curl を kill してから POST を送っても、返事が返り、残りの 1 本に change が届く（以前は返事が無く接続が切られていた）
- 画面: `playwright-cli -s=xcel open <URL>` で開き、`resize 1440 900`。`playwright-cli` は今のフォルダに `.playwright-cli/`（トークン入りの URL が載るログ）を書き、セッションもそのフォルダに結び付く。リポジトリの直下でなく、スクラッチのフォルダで打つ。screenshot で次を見る。サーバーを起動し直した後や、ビルドし直した後は、`goto <URL>` の後に `reload` も打つ。URL が `#` の後だけ違う `goto` はページを読み込み直さず、古い `app.js` が動き続ける
  - 上の帯にファイル名とシートのタブ。非表示のシートはタブに出ない。タブを押すか、左右の矢印で切り替わる
  - 固定した行と列、列の幅、行の高さ、非表示の列
  - `--demo` の 10 行ごと（4、14、24 …行目）の長いメモが右の空いたセルへはみ出し、はみ出した先に縦の罫線が無い
  - 条件付き書式の塗り（`--demo` は開始と終了の日の間）。塗ったセルの間に罫線が無い
  - 幅に収まらない数と日付は `###`
  - 結合セル（能力の確かめのブックの見出し）が 1 つのセルとして描かれる
  - セルを押すと緑の枠が付き、数式バーに番地と中身（式は `=` 付き）が出る。矢印、Enter、Tab で動き、見えない所へ出るとスクロールする
  - キーだけで帯へ出られる: 格子で F6 を押すと選んでいるタブへ、Tab で数式バー、もう一度 Tab で格子へ戻る。数式バーは打つまで編集にならない（Tab で通り抜けてもセルは動かない）
  - 文字を打つとセルの上で編集が始まり、Enter で確定して下へ、Tab で右へ、Esc で取り消す。F2 とダブルクリックは今の中身から直す。数式バーを押しても直せる。Delete で消える
  - Cmd+Z（Ctrl+Z）で元に戻し、Cmd+Shift+Z でやり直す。画面で書いた後に `xcel set` で同じセルを書いてから Cmd+Z を押すと、戻さずに帯に「ほかで変わったので、書かなかったセル」が出る
  - 日本語の入力: playwright の `keyboard.type` は変換を通らない。変換は手で確かめるか、`compositionstart` を出して editor が見える形になるかだけを見る
- 塊の取り方: `performance.getEntriesByType('resource')` で `/api/cells` の数を数える。開いた直後は見える塊だけ、スクロールして戻っても増えない、POST の後は見える塊の分だけ増える
- devicePixelRatio 2: `run-code` で CDP の `Emulation.setDeviceMetricsOverride`（`deviceScaleFactor: 2`）を送る。CSS の幅が変わらないので resize が起きず、次に描くまで canvas は 1 倍のまま。`scroller.scrollTop = 1` で描き直させてから、`canvas.width` が `scroller.clientWidth` の 2 倍かを見る。`playwright-cli screenshot` は 1 倍で撮るので、にじみは `eval '() => document.getElementById("grid").toDataURL("image/png")'` の出力を PNG に戻して見る
- 速さ: 1 フレームごとに scrollTop か scrollLeft を足しながら、requestAnimationFrame の間隔と `window.__xcel.draws`（1 回の描画の ms）を集める。読み込みは `window.__xcel` の `layout_ms`、`first_paint_ms`（形を取ってから最初の描画まで）、`cells_ready_ms`（見える塊がそろうまで）。サーバーのメモリは `ps -o rss= -p <PID>`

## コメントとチャネル

コメントは`--demo`では保存も届けもしないので、xlsx のファイルを開いて確かめる（中身の無い小さなブックで足りる）。

```sh
mkfifo <スクラッチ>/in; (sleep 300 > <スクラッチ>/in) &          # チャネルの標準入力を開いたままにする。この PID を控える
XCEL_PORT=4861 XCEL_CHANNEL_FORCE=1 ./_build/native/release/build/cmd/xcel/xcel.exe channel --root <ブックのフォルダ> < <スクラッチ>/in > <スクラッチ>/chan.out &
```

- 標準入力に`{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}`の 1 行を書くと、`chan.out`に`capabilities.experimental["claude/channel"]`と`instructions`の返事が出る
- `XCEL_PORT=4861 xcel channels`に`listening: true`のチャネルが出る。`XCEL_CHANNEL_FORCE`を外すと`false`
- `POST /api/comments`（本文`{"sheet","range","text"}`）で、返事の`sessions`が 1、`chan.out`に`notifications/claude/channel`が 1 行、`/api/events`に`event: comment`が届く。ブックの横に`<book>.xlsx.xcel.json`ができる
- `xcel comments <book>`、`xcel reply <book> c1 本文`、`xcel resolve <book> c1`が通り、別のブックを渡すと断る
- チャネルを kill した直後に送ると、`xcel channels`が空で、返事は`sessions: 0`と`unsent: true`（サーバーは落ちない）。サーバーを起動し直すと、チャネルは 2 秒ほどでつなぎ直す。標準入力を閉じると（`sleep`を kill）、チャネルは終わる
- 壊れた`<book>.xlsx.xcel.json`（`{"version":2}`）では、サーバーは起動を断り、ファイルを書き換えない

## 片付け

```sh
kill <起動したときに控えた PID>                       # 名前やポートで止めない
playwright-cli -s=<自分のセッション> close
```

スクリーンショットとログは消さない（能力の確かめのブックの画像だけは見た後に消す）。置いた場所を報告に書く。
