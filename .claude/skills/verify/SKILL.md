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

写した先では `mise.toml` が信頼されておらず、`mise exec -- moon` は `Config files ... are not trusted` で止まる。リポジトリの中で `mise exec -- which moon` を打ってバイナリのパスを控え、写した先ではそのフォルダを `PATH` の先頭に足して `moon build` を打つ。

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
- 保存: テスト用のブックは python3 の `zipfile` で最小の xlsx（`[Content_Types].xml`、`_rels/.rels`、`xl/workbook.xml`（`<calcPr calcId="191029"/>` 付き）、`xl/_rels/workbook.xml.rels`、`xl/worksheets/sheet1.xml`）を組み、複製を `<名前>.orig.xlsx` に残す。計算できない式（`<f>NOSUCHFN(A1)</f><v>7</v>`）を持つブックと持たないブックを作る。ブックを相対パスで `xcel-serve` に開き、`XCEL_PORT=<port> xcel set <ブック> A1 5` の後に `XCEL_PORT=<port> xcel save <ブック>` を打つ
  - 終了コード 0、`{"saved": 絶対パス, "version", "full_calc_on_load"}`。同じフォルダに `<ブック>.xcel-saving` が残らない
  - `xcel diff <複製> <ブック>` に、書いたセルと下流の式のセルだけが出る。何も書かずに save したファイルは `cmp` で複製と同じ
  - `full_calc_on_load` は、計算できない式を持つブック（開いたときか、`set` でそういう式を書いたとき）で true、無ければ false。`unzip -p <ブック> xl/workbook.xml | grep -o '<calcPr[^>]*>'` で `fullCalcOnLoad="1"` の有無を見る。一度 true になったら、式を直しても下りない
  - 続けてもう 1 回 save すると `cmp` で同じバイト列。`xcel changes` の中身と `GET /api/book` の `version` は save の前後で変わらない
  - サーバーを止めて同じブックで開き直すと、書いた値が `GET /api/cells` と `xcel read` に出る
  - `--demo` に `POST /api/save` は 409 と `{"error"}`。`xcel save` は、サーバーへ送る前に「ファイルを開いていない」で終了コード 1。書けないフォルダ（`chmod a-w`）では 500 と `{"error"}` で、一時ファイルは残らない
- 格子が伸びる: 格子はシートの値のある範囲の先に 200 行と 26 列を足して描く（値が数行のブックでは 202 行）。最後の近くのセルに書くと（画面からでも `xcel set` からでも）、`#spacer` の高さか幅が伸び、`#addr`（選んでいるセル）、`scroller.scrollTop`、編集中の `#editor` の値は残る。`#spacer` の高さは行の高さの合計 + 22px、幅は列の幅の合計 + 46px
- 書式（色、揃え、罫線、日付）: `python3 -I .claude/skills/verify/make_style_book.py <スクラッチ>/work` で、`styled.xlsx`（theme1.xml の accent1 が FF0000、accent2 が 00AA00、indexedColors の 10 番が FF8800）と、同じセルでテーマと indexedColors を持たない `notheme.xlsx`、それぞれの `.orig.xlsx` を作る。2 つを別のポートで開き、`GET /api/cells?name=S&r=0&c=0` と画面（`resize 1100 380` で全部が収まる）を比べる
  - 色: styled は A1（塗り theme 4）が `#FF0000`、B1（塗り indexed 10）が `#FF8800`、C1 の文字（theme 5）が `#00AA00`。notheme は Office の既定の `#4472C4`、`#FF0000`、`#ED7D31`
  - 横の揃え: 塊の 6 つ目（flags）の 4 と 8 のビットが揃え（0 左、4 右、8 中央）、16 が数。3 行目は A3 中央 8、B3 右 4、C3 左の数 16、D3 centerContinuous 8、E3 標準の文字 0、F3 標準の数 20、G3 中央の数 24
  - 罫線: 罫線のあるセルだけ 7 つ目に、塊の `borders`（異なる罫線を 1 回ずつ並べた `[上, 右, 下, 左]` の表）の位置が付き、罫線だけのセル（B5、D5、H5、J5、L5、B11）も送られる。罫線の無いセルは 6 つのまま。下に挙げる `[3,0]` などは、`borders` の表の中の 1 辺の形。5 行目は B5 細線、D5 太線 `[3,0]`、F5 下だけ二重線 `[3,5]`、H5 点線 `[1,1]`、J5 マゼンタの中線 `[2,0,"#FF00FF"]`、L5 テーマ色の細線（styled は `#00AA00`）。B8:D9 の結合は外周だけが描かれる。細い線は screenshot を `sips -c <高さ> <幅> --cropOffset <y> <x>` で切り出し、`sips -Z <幅>` で拡大して見る
  - 日付の形式: 画面で、標準の D11 に `2026/12/5` を打つと `12/5/2026`、セルの無い E11 に `2026/12/5 9:30` を打つと 22 の形式（列が狭いと `###`）、0.00 の C11 に打つと `46361.00` のまま。打った後の Cmd+Z で空と元の書式に戻り、Cmd+Shift+Z で日付の形式も戻る。戻したセルに `42` を打つと `42`。セルの位置は、列の中心の x が A 90、B 180、C 268、D 357、E 446、F 535、行 r の y が 110 + (r-1)*20
  - 日付を打って保存: `XCEL_PORT=<port> xcel set notheme.xlsx B11 2026/12/5`（B11 は細線、`vertical="top"`、`wrapText` の xf 12）の後に `xcel save`。`unzip -p <ブック> xl/styles.xml | grep -o '<cellXfs.*</cellXfs>' | sed 's#<xf #\n<xf #g'` で、末尾に xf 12 を写して `numFmtId="14"` と `applyNumberFormat="1"` だけが違う xf が足され、元の 17 個は変わらない。2 つめの標準のセルに日付を打っても、同じ xf を使い回す。`xcel diff <複製> <ブック>` には書いたセルだけが出る
- 行と列の挿入と削除: `python3 -I .claude/skills/verify/make_cols_book.py <スクラッチ>/work` で `cols.xlsx`（S1 に値と式と `<cols>` の幅、S2 に S1 を指す式と `SUM(S1!B:B)`、Edge の XFD1 に値）と `cols.orig.xlsx` を作り、`xcel-serve` で開く。`xcel insert-cols <ブック> --sheet S1 C 2`、`xcel delete-cols <ブック> --sheet S1 B`、`xcel insert-rows <ブック> --sheet S1 1` を打ち、返事の `edit.axis`、`/api/events` の `event: rows` を見る
  - `xcel read` と `xcel dump` はファイルを直に読むので、`save` するまで編集の前の中身を返す。編集の後の値は `GET /api/cells?name=S&r=0&c=0` で見て、式と `<cols>` は `xcel save` の後に `xcel dump <ブック>` と `unzip -p <ブック> xl/worksheets/sheet1.xml` で見る
  - 断る例: `insert-cols <ブック> 3`（列の文字でない）と `XFE` は使い方の誤りで終了コード 1。小文字の `c` は C 列として通る。`insert-cols <ブック> --sheet Edge A` は XFD1 を押し出すので終了コード 1 で、`GET /api/book` の `version` が上がらない
- 人の変更: 画面でセルを直すと `xcel changes <ブック>` に `before` と `after` が出る。`xcel set` で書いたセルは出ない。画面で書いて元に戻したセルも出ない
- 切れた SSE: SSE を 2 本つなぎ、1 本の curl を kill してから POST を送っても、返事が返り、残りの 1 本に change が届く（以前は返事が無く接続が切られていた）
- 画面: `playwright-cli -s=xcel open <URL>` で開き、`resize 1440 900`。`playwright-cli` は今のフォルダに `.playwright-cli/`（トークン入りの URL が載るログ）を書き、セッションもそのフォルダに結び付く。リポジトリの直下でなく、スクラッチのフォルダで打つ。screenshot で次を見る。サーバーを起動し直した後や、ビルドし直した後は、`goto <URL>` の後に `reload` も打つ。URL が `#` の後だけ違う `goto` はページを読み込み直さず、古い `app.js` が動き続ける。`playwright-cli mousewheel` は、`--help` の順と違い、1 つめの数が縦、2 つめが横に効く。負の数は `mousewheel -- -9000 0` と `--` の後に書く。続けて打つと前のスクロールが効く前に次が届くことがあるので、間に `sleep 0.5` を置き、`scrollTop` を読んで確かめる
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
