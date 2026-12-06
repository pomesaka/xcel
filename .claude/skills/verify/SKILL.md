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

- 既定のポートは 4848。確かめでは別のポート（4861 など）を使う。ほかのセッションが同じポートで動かしていることがあるので、起動の前に `lsof -nP -iTCP:<port> -sTCP:LISTEN` が空かを見る。使われていると、ログに `Address already in use` が出てプロセスは終わる
- 1 行目に `http://127.0.0.1:<port>/#k=<トークン>` が出る。トークンは `~/.cache/xcel/token` にある。会話、ファイル、ログに書き写さない。2 行目は `open_ms`（読み込み）と `recalc_ms`（開いたときの再計算）
- `XCEL_TODAY=yyyy-mm-dd` で TODAY() の日を決める。無ければ手元の日付
- `--demo` の大きさは `XCEL_DEMO_ROWS`、`XCEL_DEMO_COLS`。`XCEL_DEMO_DENSE=1` で全部のセルに文字を入れる（いちばん重い場合。このときガントの塗りは条件付き書式でなくセルの書式）
- 能力の確かめのブックは `XCEL_CAPABILITY_XLSX` のパスで開く。取引先の資料なので、スクリーンショットはスクラッチの場所に置き、見た後に消す。値、シート名、人の名前を報告やコミットに写さない
- サーバーは `GET /app.js` のたびに、起動したフォルダからの相対パス `_build/js/release/build/web/web.js`（`XCEL_WEB_JS` で変えられる）を読み直す。リポジトリの直下で起動する。ブックのフォルダ（スクラッチの work など）で起動するときは、`XCEL_WEB_JS=<写した先>/_build/js/release/build/web/web.js` を付ける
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

- API: トークン無しは 401、Host か Origin が違えば 403。`GET /api/book`（ファイル名とシート）、`GET /api/sheet?name=S`（形。無いシートは 404）、`GET /api/cells?name=S&r=0&c=0`（塊。負の番号は 400）、`GET /api/table?name=S&range=A1:F12&header_rows=1`（xwb の表の要素。書いて保存していない値も入る。無いシートは 404、読めない `range` と `header_rows`、無い `key` は 400）
- 書き込みと SSE: `curl -N "http://127.0.0.1:<port>/api/events?k=<トークン>"` をつないだまま、`curl -X POST -H "x-xcel-token: <トークン>" -H 'content-type: application/json' --data-binary '{"sheet":"WBS","cells":[{"at":"B3","value":"abc"}]}' http://127.0.0.1:<port>/api/set` を送ると、返事と同じ JSON の `event: change` が届き、`version` が 1 増える。本文の形と断る場合は `docs/agent-guide.md` の「書く」と `cmd/xcel-serve/edit.mbt` の `parse_set_request` にある。式は `"value"` でなく `{"at":"G1","formula":"TEXT(1234.5,\"#,##0.00\")"}`（先頭の `=` を付けない）で送る。`"value":"=…"` は文字として書かれる（形は `src/view/entry.mbt` の `entry_of_json`）。開いている画面は、どのシートの change でも今のシートの見える塊を取り直す（条件付き書式は別のシートのセルを読むことがある）。SSE をつなぎ直したときも取り直す
- CLI の書き込み: ファイルから開いたサーバー（`--demo` は断る）に、`XCEL_PORT=<port> ./_build/native/release/build/cmd/xcel/xcel.exe set <同じブック> A1 =1+2`。開いている画面のセルが変わる。別のブックのパスか、サーバーを止めてから打つと、終了コード 1 と `{"error"}`
- 保存: テスト用のブックは python3 の `zipfile` で最小の xlsx（`[Content_Types].xml`、`_rels/.rels`、`xl/workbook.xml`（`<calcPr calcId="191029"/>` 付き）、`xl/_rels/workbook.xml.rels`、`xl/worksheets/sheet1.xml`）を組み、複製を `<名前>.orig.xlsx` に残す。計算できない式（`<f>NOSUCHFN(A1)</f><v>7</v>`）を持つブックと持たないブックを作る。ブックを相対パスで `xcel-serve` に開き、`XCEL_PORT=<port> xcel set <ブック> A1 5` の後に `XCEL_PORT=<port> xcel save <ブック>` を打つ
  - 終了コード 0、`{"saved": 絶対パス, "version", "full_calc_on_load"}`。同じフォルダに `<ブック>.xcel-saving` が残らない
  - `xcel diff <複製> <ブック>` に、書いたセルと下流の式のセルだけが出る。何も書かずに save したファイルは `cmp` で複製と同じ。ただし揮発性の関数（`OFFSET`、`INDIRECT`、`NOW` など）を使う式とその下流は、開いたときに計算し直すので、保存された値が計算と違うブックでは `<v>` が変わる（`xcel diff` は両方を計算し直して読むので何も出ない）
  - `full_calc_on_load` は、計算できない式を持つブック（開いたときか、`set` でそういう式を書いたとき）で true、無ければ false。`unzip -p <ブック> xl/workbook.xml | grep -o '<calcPr[^>]*>'` で `fullCalcOnLoad="1"` の有無を見る。一度 true になったら、式を直しても下りない
  - 続けてもう 1 回 save すると `cmp` で同じバイト列。`xcel changes` の中身と `GET /api/book` の `version` は save の前後で変わらない
  - サーバーを止めて同じブックで開き直すと、書いた値が `GET /api/cells` と `xcel read` に出る
  - `--demo` に `POST /api/save` は 409 と `{"error"}`。`xcel save` は、サーバーへ送る前に「ファイルを開いていない」で終了コード 1。書けないフォルダ（`chmod a-w`）では 500 と `{"error"}` で、一時ファイルは残らない
- 格子が伸びる: 格子はシートの値のある範囲の先に 200 行と 26 列を足して描く（値が数行のブックでは 202 行）。最後の近くのセルに書くと（画面からでも `xcel set` からでも）、`#spacer` の高さか幅が伸び、`#addr`（選んでいるセル）、`scroller.scrollTop`、編集中の `#editor` の値は残る。`#spacer` の高さは行の高さの合計 + 22px、幅は列の幅の合計 + 46px
- 数式の構文と評価: 書式も規則も要らないので、python3 の `zipfile` で最小のブックを組む（「保存」の部品に、Sheet1 の B2=2、B9=9 と、別のシート Trim の B2:C3 に値）。式は `XCEL_PORT=<port> xcel set <ブック> --sheet Sheet1 E1 '=SUM((B2,B9))'` で書き、返事の `written[].after.formula`（読み直した綴り）と `cells[].text`（値）を見る。保存の前の式は `GET /api/cell?name=<シート>&at=<番地>` の `input`、ファイルに書いた綴りは `xcel save` の後に `unzip -p <ブック> xl/worksheets/sheet1.xml` の `<f>`（`[y]` は `_xlop.y`、LAMBDA の引数は `_xlpm.`）、CLI の綴りは `xcel dump`
  - 括弧の無い和の名前（`<definedName name="_xlnm.Print_Area" localSheetId="0">Sheet1!$A$1:$B$2,Sheet1!$D$1</definedName>`）は読める。`insert-rows`、`move`、`delete-cols` の後に `xcel save` し、`unzip -p <ブック> xl/workbook.xml | rg -o '<definedName [^>]*>([^<]*)' -r '$1'` で括弧の無いままずれたか（1 行目の上に挿入で `Sheet1!$A$2:$B$3,Sheet1!$D$2`）を見る。`<definedName[^>]*>` と書くと `<definedNames>` にも当たり、空の行が混ざる。xcel がまだ読めない名前があると、`insert-rows`、`delete-rows`、`move` は「式を読めないので、参照をずらせない」で断る
  - 名前に番地と同じ形の名前（`N2`）を付けたブックは作らない。Excel では付けられない名前で、xcel は式の `N2` をセルの番地として読む
  - 読めない名前を使う式の保存の値と `full_calc_on_load` は、計算できない式（`NOSUCHFN(B9)`）を同じ所に置いたブックと並べて比べる
- 書式（色、揃え、罫線、日付）: `python3 -I .claude/skills/verify/make_style_book.py <スクラッチ>/work` で、`styled.xlsx`（theme1.xml の accent1 が FF0000、accent2 が 00AA00、indexedColors の 10 番が FF8800）と、同じセルでテーマと indexedColors を持たない `notheme.xlsx`、それぞれの `.orig.xlsx` を作る。2 つを別のポートで開き、`GET /api/cells?name=S&r=0&c=0` と画面（`resize 1100 380` で全部が収まる）を比べる
  - 色: styled は A1（塗り theme 4）が `#FF0000`、B1（塗り indexed 10）が `#FF8800`、C1 の文字（theme 5）が `#00AA00`。notheme は Office の既定の `#4472C4`、`#FF0000`、`#ED7D31`
  - 横の揃え: 塊の 6 つ目（flags）の 4 と 8 のビットが揃え（0 左、4 右、8 中央）、16 が数。3 行目は A3 中央 8、B3 右 4、C3 左の数 16、D3 centerContinuous 8、E3 標準の文字 0、F3 標準の数 20、G3 中央の数 24
  - 罫線: 罫線のあるセルだけ 7 つ目に、塊の `borders`（異なる罫線を 1 回ずつ並べた `[上, 右, 下, 左]` の表）の位置が付き、罫線だけのセル（B5、D5、H5、J5、L5、B11）も送られる。罫線の無いセルは 6 つのまま。下に挙げる `[3,0]` などは、`borders` の表の中の 1 辺の形。5 行目は B5 細線、D5 太線 `[3,0]`、F5 下だけ二重線 `[3,5]`、H5 点線 `[1,1]`、J5 マゼンタの中線 `[2,0,"#FF00FF"]`、L5 テーマ色の細線（styled は `#00AA00`）。B8:D9 の結合は外周だけが描かれる。細い線は screenshot を `sips -c <高さ> <幅> --cropOffset <y> <x>` で切り出し、`sips -Z <幅>` で拡大して見る
  - 日付の形式: 画面で、標準の D11 に `2026/12/5` を打つと `12/5/2026`、セルの無い E11 に `2026/12/5 9:30` を打つと 22 の形式（列が狭いと `###`）、0.00 の C11 に打つと `46361.00` のまま。打った後の Cmd+Z で空と元の書式に戻り、Cmd+Shift+Z で日付の形式も戻る。戻したセルに `42` を打つと `42`。セルの位置は、列の中心の x が A 90、B 180、C 268、D 357、E 446、F 535、行 r の y が 110 + (r-1)*20
  - 日付を打って保存: `XCEL_PORT=<port> xcel set notheme.xlsx B11 2026/12/5`（B11 は細線、`vertical="top"`、`wrapText` の xf 12）の後に `xcel save`。`unzip -p <ブック> xl/styles.xml | grep -o '<cellXfs.*</cellXfs>' | sed 's#<xf #\n<xf #g'` で、末尾に xf 12 を写して `numFmtId="14"` と `applyNumberFormat="1"` だけが違う xf が足され、元の 17 個は変わらない。2 つめの標準のセルに日付を打っても、同じ xf を使い回す。`xcel diff <複製> <ブック>` には書いたセルだけが出る
  - 書式を変える口: `styled.xlsx` を開き、`/api/events` を聞きながら `XCEL_PORT=<port> xcel format styled.xlsx F3:G3 --num-fmt 0.00`、`xcel format styled.xlsx E3 --bold --fill '#FFFF00' --align right`、`xcel format styled.xlsx H1:H2 --fill '#123456'`（空のセル）、`xcel format styled.xlsx A1 --fill none` を打つ。返事の `formatted[].at` と `cells[].text`（F3 は `456.00`）、`event: format` が 1 回ずつ届くこと、`GET /api/cells?name=S&r=0&c=0` の 6 つ目の flags（1 太字、揃えは 4 右 8 中央、16 数）と塗りを見る。同じ書式をもう 1 回当てると `formatted` が空で `version` は上がらず、event も来ない
  - 書式の保存: `xcel save` の後に `python3 -I .claude/skills/verify/styles_check.py styled.orig.xlsx styled.xlsx` で、元の fonts、fills、cellXfs などが先頭にそのまま残り count が合うか（最後の行が `STYLES_OK`）を見る。件数と真偽だけを出すので、能力の確かめのブックにも使える。`xcel read` はファイルを読み直すので保存の後に表示の文字が変わる。何も変えずに（同じ書式を当て直しただけでも）保存したファイルは `cmp` で元と同じ
  - 書式の誤り: `--fill red`、範囲 `ZZZ`、`--bold --no-bold`、項目なしは、終了コード 1、標準出力は空、標準エラーに `{"error"}`
- 書式の帯（画面）: `styled.xlsx` を開き `resize 1280 800`。`make_comment_book.py` の `cb.xlsx` と `merge.xlsx` は `styles.xml` を持たないので、`GET /api/book` の `can_format` が false で、書式のボタン（結合と解除を除く）は `aria-disabled="true"`、`title` が「このブックは styles.xml を持たないので、書式を変えられない」になり、押せない。⌘B は `/api/format` を送らず `#status` に同じ理由を出す。結合と解除、390 幅の `#fmt-toggle` は押せる。書式の確かめには使えない。見出しは `/api/set` で A13:F13 に文字を書いて作る。列の中心の x は A 90、B 180、C 268、D 357、E 446、F 535、行 r の y は 112 + (r-1)*20（390 の幅で「書式」を開くと帯が 36px 伸び、y は 192 + (r-1)*20）
  - 判定は帯の `aria-pressed`、`#fmt-fill` の `aria-label`、`GET /api/cell?sheet=S&at=<番地>` の `format`（`{"bold","fill","align"}`。条件付き書式は入らない）で見る。塊の flags は標準の数でも右（4）を持つので、揃えを決めたかは `format.align` で見る
  - 帯のボタンは `run-code` の `page.click('#fmt-bold')` で押す。`playwright-cli click` は snapshot の ref を取り、CSS のセレクタは効かない。押した後も `document.activeElement.id` が `editor` のままか見る。`aria-disabled="true"` のボタンは playwright が「not enabled」で 5 秒待って失敗するので、押せないボタンを押して何も送らないことを見るときは `page.click('#fmt-unmerge', { force: true })` で押す
  - ほかから変える: `XCEL_PORT=<port> xcel format styled.xlsx C3 --fill '#123456'` を、画面で帯を押した後と Cmd+Z の前の間に打つ。2 つめのタブは `run-code` の中で `page.context().newPage()` を作り `page.url()` へ `goto` すると、トークンを打たずに開ける
  - 65536 セルを超える範囲は `styled.xlsx` の格子（224 行 × 37 列ほど）では作れない。`--demo` を別のポートと別のセッション（`-s=demo`）で開き、A 列を押してから `scroller.scrollTop = 12000; scrollLeft = 6000` の後に Shift を押しながら右下を押す（A302:GZ633 ほど）。範囲の内で当てると全部のセルに付くので、Cmd+Z で戻す
  - 条件付き書式の塗り: `--demo` を開いた直後の N2（x 812、y 152）は条件付き書式で青いが、`#fmt-fill` は「塗りなし」
  - シートを開く前の「書式」: `route '**/api/sheet*' --status 500 --body '{"error":"x"}'` の後に `reload` すると、シートを開けないまま帯が残る。終わったら `unroute`
- 行と列の挿入と削除: `python3 -I .claude/skills/verify/make_cols_book.py <スクラッチ>/work` で `cols.xlsx`（S1 に値と式と `<cols>` の幅、S2 に S1 を指す式と `SUM(S1!B:B)`、Edge の XFD1 に値）と `cols.orig.xlsx` を作り、`xcel-serve` で開く。`xcel insert-cols <ブック> --sheet S1 C 2`、`xcel delete-cols <ブック> --sheet S1 B`、`xcel insert-rows <ブック> --sheet S1 1` を打ち、返事の `edit.axis`、`/api/events` の `event: rows` を見る
  - `xcel read` と `xcel dump` はファイルを直に読むので、`save` するまで編集の前の中身を返す。編集の後の値は `GET /api/cells?name=S&r=0&c=0` で見て、式と `<cols>` は `xcel save` の後に `xcel dump <ブック>` と `unzip -p <ブック> xl/worksheets/sheet1.xml` で見る
  - 断る例: `insert-cols <ブック> 3`（列の文字でない）と `XFE` は使い方の誤りで終了コード 1。小文字の `c` は C 列として通る。`insert-cols <ブック> --sheet Edge A` は XFD1 を押し出すので終了コード 1 で、`GET /api/book` の `version` が上がらない
- こぼれる式: `xcel set <ブック> B1 '=SEQUENCE(3)'` の後に `GET /api/cell?name=S&at=B2` で、こぼれた値を見る。`xcel read` はファイルを直に読み、xcel の保存は `cm` を書かないので、保存した後の read は `"spill"` でなく `"array"` を出す。`"spill"` を見るには、`<c r="B1" cm="1"><f t="array" ref="B1:B3">` を持つブックを python3 の zipfile で作って read する
- こぼれる式の画面: こぼれた範囲のセルに打つと持ち主が `#SPILL!` になり、Cmd+Z でこぼし直す（空に戻る）。返事の `written[].before` は、こぼれた値でなく `{"value":null}`
- 行の高さと列の幅: `cols.xlsx` を開き、`/api/events` を聞きながら `XCEL_PORT=<port> xcel col-width cols.xlsx --sheet S1 B:C 15`（元の `<col>`）、`F 8.5`（情報の無い列）、`A default`、`xcel row-height cols.xlsx --sheet S1 1 25`、`10 40`（行の無い所）、`3:5 18`、`1:2 default` を打つ。返事の `before`（`null` は既定）と同じ JSON の `event: size` が届き、`GET /api/sheet?name=S1` の `col_widths`、`row_heights` が変わる。同じ大きさをもう 1 回送ると `version` は上がらず、event も来ない
  - 属性が残るか: `python3 -I .claude/skills/verify/make_size_book.py <スクラッチ>/work` の `size.xlsx`（`<col>` に style、hidden、outlineLevel、`<row>` に spans、s、customFormat、hidden）で、大きさを変えて `xcel save` し、`unzip -p size.xlsx xl/worksheets/sheet1.xml | rg -o '<cols>.*</cols>|<row [^>]*>'` を `size.orig.xlsx` と比べる。変わるのは `<col>` の min、max、width と `<row>` の ht、customHeight だけ。元の大きさか default に戻して保存すると `<row>` は元の文字に戻る（`<cols>` は分かれたまま `min="2" max="2"` などで残る）。何も変えずに save したファイルは `cmp` で元と同じ
  - 挿入と削除と混ぜる: `insert-cols`、`col-width`、`delete-cols`、`row-height`、`insert-rows` を混ぜて打ち、save の前と、xcel-serve を起動し直した後の `GET /api/sheet` を `jq -c 'del(.chunk)'` で比べる。挿入した列は左の列の幅を写す
  - 誤り: `row-height <ブック> 0 10`、`3 1e3`、`col-width <ブック> 3 10`、`D:B 10`、幅 256、高さ 410、0 は、終了コード 1、標準出力は空、標準エラーに `{"error"}`。255 と 409 は通る
  - 能力の確かめのブックでは、複製を `--sheet` 無しで（最初のシートに）変えて save し、`python3 -I .claude/skills/verify/size_check.py <元> <保存した> 2,3`（変えた行の番号）で見る。件数と真偽だけを出す。`other_parts_differ 0`、`first_sheet_same_except_cols_and_rows True`、変えた行の `changed_attrs` が ht と customHeight だけなら通り。続けて `xcel resave <保存した> <スクラッチ>/out.xlsx` の `same` が true
  - 画面の見出しの境: `size.xlsx`（A 10、B:D 20、F 非表示、行 1 が 20pt、行 3 非表示、行 4 が 30pt）を開き `resize 1280 800`。境の座標は `/api/sheet` から求める。列の px は `floor(幅 * 7 + 5)`（既定の幅は 8.43 で 64px）、行の px は `round(ポイント * 4 / 3)`（既定 15pt で 20px）、非表示は 0。列 i の右端の x は `#scroller` の left + 46 + （A から i までの px の和）、見出しの y は top + 10。行 i の下端の y は top + 22 + （1 行目から i までの px の和）、見出しの x は left + 20。size.xlsx では A|B 75、B|C 220、E と非表示の F の境 574、行 2 の下端 47（行 3 が非表示）。カーソルは `document.getElementById("scroller").style.cursor`（境の ±4px で `col-resize` か `row-resize`、ほかは空）
  - 押して動かす: `run-code` の `page.mouse.move`、`down`、`move` を 2 回、`up`。送った本文は「コメントのパネル」の fetch を包む init script を張って `window.__posts` で読む（init script は `run-code` のたびに足されるので、`if (window.__wrapped) return; window.__wrapped = true;` で 1 回だけ包む。包みが 2 重だと POST が 2 回ずつ記録される）。`{"sheet","at","count":1,"width"|"height","base"}` が 1 回、動かさずに離すと 0 回。非表示の F の隣の境は `at` が 4（E）、行 2 の下端は `at` が 1。左へ大きく引くと幅 1（12px）で止まる。窓の右端（x 1279）で離しても送る
  - ダブルクリック: `page.mouse.dblclick`。列は画面で測った文字の幅で送り、行は `"height": null`。非表示の行の文字は測らない（`xcel set size.xlsx A3 <長い文字>` の後に A の境で幅 2.43 ほど）。文字の無い列（G）は送らない。結合の中の文字も測らない（`merge.xlsx` の B8 に長い文字を書いて B の境で、B5 の 3 だけの幅 1.14 ほど）。見えていない塊の文字も測る（`xcel set size.xlsx --sheet S1 C5000 <長い文字>` の後に C の境で幅 67 ほど）。塊が取れないときは、`page.route(/\/api\/cells\?.*&r=([3-9]|\d\d)&/, …500…)` を張ってから `reload` し、C の境をダブルクリックすると送らず `#status` に「列の文字を読めなかったので、幅を合わせなかった」。`unroute` の後にもう 1 回で送る。`#status` が 2 行になると帯が伸び、格子が 12px ほど下へずれるので、境の座標は操作の前に `#scroller` の位置から測り直す
  - 断られる: `page.route('**/api/cols/width', r => r.fulfill({status: 409, …}))` でドラッグすると、離した後に元の幅へ戻り（元の境の上でカーソルが `col-resize`）、`#status` に「列の幅を変えられなかった（409）: <error>」。次に通ると消える
  - 編集の中身待ち: init script に `if (window.__delay && String(u).includes(window.__delay)) return new Promise(r => setTimeout(r, 3000)).then(() => f(u, o));` を足し、`window.__delay = "/api/cell?"` の後にセルを押して F2、すぐに境をダブルクリックすると、何も送らない
  - 固定: `fz.xlsx`（1 行 1 列を固定）で `scrollLeft = 100; scrollTop = 50` にすると、固定の A の中（left + 46 + 28、スクロールした B の右端が重なる）は掴まず、left + 46 + 156 は D（`at` 3）、left + 46 + 64 は固定の A（`at` 0）、行は top + 22 + 30 が 4 行目（`at` 3）
  - ほかからの変更: 画面で `performance.getEntriesByType("resource")` の `/api/sheet?` の数を数え、`xcel col-width size.xlsx --sheet S1 G 30` の後に 1 増え、`--sheet S2`（開いていないシート）では増えない。`xcel merge` も同じ
- 結合と解除: `python3 -I .claude/skills/verify/make_merge_book.py <スクラッチ>/work` で `merge.xlsx` と `merge.orig.xlsx` を作る（S は `<mergeCells>` に B8:C9、E8:F8 を持ち、C9 に値。N は `<mergeCells>` を持たず、sheetData の後ろに autoFilter、dataValidations、pageMargins）。`/api/events` を聞きながら `XCEL_PORT=<port> xcel merge merge.xlsx --sheet S G2:H4`（空）、`--sheet S D2:E3`（左上の D2 だけに値）、`xcel unmerge merge.xlsx --sheet S B8:F9`（2 つ外れる）、`--sheet N A2:B3` を打つ。返事と同じ JSON に `"op"` を足した `event: merge` が届き、`GET /api/sheet?name=S` の `merges`（`[上の行, 左の列, 下の行, 右の列]`、0 から数える）が変わる。外れるものが無い unmerge は `version` が上がらず、event も来ない
  - 断る例: `--sheet N A1:B1`（B1 に値）、`--sheet S A5:B6`（B5 に式）、`D3:D4`（結合と重なる。`blocking` は無い）、`G1`（1 セル）、`xcel set merge.xlsx --sheet S J1 '=SEQUENCE(3)'` の後の `J2:K2`。終了コード 1、標準エラーに `{"error", "blocking"}`、`version` は上がらない。CLI の誤り（範囲の抜け、`B2:`、引数の余り）も終了コード 1 と `{"error"}`
  - 結合の中へ書く: 結合の左上でないセル（S の C9 など）への `xcel set` は `skipped` の `why` が `merged`（`merge` に結合）で終了コード 1。左上と結合の外は書け、`''` で空にするのは受ける
  - 保存: `xcel save` の後に `python3 -I .claude/skills/verify/merge_parts.py merge.orig.xlsx merge.xlsx`。変えたシートが `same_except_mergeCells True`、`order_ok True`（`<mergeCells>` が CT_Worksheet の順の位置）、ほかの部品は `non_sheet_parts_differ 0`。件数と真偽だけを出すので、能力の確かめのブックにも使える。`xcel read` の `merged` は保存の後に変わる。結合を足して外しただけで保存すると `cmp` で元と同じ（既にある結合を外して足し直すと、`<mergeCell>` の並びが変わる）。行と列の挿入と削除を混ぜたときは `same_except_mergeCells` が False になるので、save の前と起動し直した後の `merges` を比べる
  - 画面の「結合」「解除」: `merge.xlsx` を開き `resize 1280 800`。列はどれも 64px、行は 20px なので、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10。`#fmt-merge` と `#fmt-unmerge` の `aria-disabled` を見る。A1 は両方 true、B8（結合 B8:C9）は結合 true と解除 false、G2 から Shift で H3 は結合 false と解除 true。押すと `/api/merge` に `{"sheet","range":"G2:H3","base"}` が 1 回、`event: merge` で `/api/sheet` を取り直して解除が押せるようになる。C9 から Shift で D10 は `#addr` が B8:D10 に広がり、解除で B8:D10 を送る。断られる例は N のタブ（`page.getByRole("tab", {name: "N"})`）の A1:B1 で、`#status` に「結合できなかった（409）: …（B1）」
- 表、メモ、図のあるシート: `python3 -I .claude/skills/verify/make_placed_book.py <スクラッチ>/work` で `placed.xlsx` と `placed.orig.xlsx` を作る（P の表 T1 が A2:B6 で B は計算列 `A*2`、メモが D4 と D10、図は E2:G5 の twoCellAnchor と A12 の oneCellAnchor）。編集ごとに作り直したブックで `xcel-serve` を起動し、`insert-rows`、`delete-rows`、`insert-cols`、`delete-cols`、`move`、`sort` の後に `xcel save` して、`unzip -p placed.xlsx xl/tables/table1.xml`（`ref`、`autoFilter`、`calculatedColumnFormula`）、`xl/comments1.xml`（`<comment ref>`）、`xl/drawings/vmlDrawing1.vml`（`x:Row`、`x:Column`、`x:Anchor`）、`xl/drawings/drawing1.xml`（`xdr:from`、`xdr:to` の `xdr:row`、`xdr:col`）を見る。断る例（表の見出しの行の削除、`delete-rows 3 4`、`insert-cols B`、`delete-cols E 3`、表、メモ、図に掛かる元か先の `move` と `sort`）は終了コード 1 で `GET /api/book` の `version` が上がらない。消えたメモは返事の `comments_removed`（xcel のコメントの id）に出ないので、comments1.xml で見る。保存の後は `python3 -I scripts/xlsx-validate.py --baseline placed.orig.xlsx placed.xlsx`
- 範囲の移動: `python3 -I .claude/skills/verify/make_move_book.py <スクラッチ>/work` で `move.xlsx` と `move.orig.xlsx` を作る（S、T、H の 3 枚。式、名前の定義 Tot と Rng、結合 E1:F2、太字の A4、H!A1 のハイパーリンク）。`XCEL_PORT=<port> xcel move move.xlsx --sheet S A1:A4 J1`、`--sheet S --to-sheet T B1:C1 D1`、`--sheet S K10 G1`（H1 が `#REF!`）を打つ。返事の `undo` を curl で `POST /api/move` へ送ると元に戻り、その返事の `undo` でやり直せる。`xcel read` はファイルを読むので、保存の前の中身は `GET /api/cell?name=S&at=B1` の `input` で見る。保存して起動し直した後の名前の定義は `unzip -p move.xlsx xl/workbook.xml` で見る。断る例は `E1:E2 Z1`（結合）、H の `A1 C1`（ハイパーリンク）、`J2:K2 XFD1`（400）で、どれも `version` は上がらない。元と同じ所への移動（`J2:J5 J2`）も `version` は上がらない
- 並べ替え: `python3 -I .claude/skills/verify/make_sort_book.py <スクラッチ>/work` で `sort.xlsx` と `sort.orig.xlsx` を作る（S の A1:E9。1 行目は見出し、A は id の 1..8、B は数、文字、TRUE/FALSE、空の混ざった鍵、C は `=A{r}*10`、D は 1 つ上の `=A{r-1}`、E は x と y。範囲の外の G1 `=B3`、G2 `=A2`、G3 `=SUM(A2:A9)`。M は結合 A2:B2）。`XCEL_PORT=<port> xcel sort sort.xlsx --sheet S A1:E9 --key B --header` で A2:A9 の id が 5,1,8,2,6,7,3,4、`--key B:desc` で 3,7,6,2,1,8,5,4（空の id 4 は降順でも最後）、`--key E,B:desc` で 3,7,2,8,5,6,1,4。並びは `GET /api/cells?name=S&r=0&c=0` の A 列、式は `GET /api/cell?name=S&at=C2` の `input` で見る。返事の `undo` を curl で `POST /api/sort` へ送ると元に戻り、その返事の `undo` でやり直せる。`xcel hide-rows sort.xlsx --sheet S 5` の後の `--key B` は 5,1,8,4,2,6,7,3（id 4 の行が動かない）。断る例は `--sheet M A1:B4 --key A`（結合、409）と `--sheet S A1:E9 --key G`（範囲の外、400）で、どちらも終了コード 1 と `{"error"}`。保存の後は `xcel read sort.xlsx --sheet S --range A1:G9` と `python3 -I scripts/xlsx-validate.py --baseline sort.orig.xlsx sort.xlsx` で見る
- シートの足し、名前の変更、削除: `python3 -I .claude/skills/verify/make_sheets_book.py <スクラッチ>/work` で `sheets.xlsx` と `sheets.orig.xlsx` を作る（Data、`空白 入り`、Calc。Calc はほかの 2 枚を指す式、全体とシートだけの名前の定義、条件付き書式と入力規則の式、ハイパーリンクの location を持ち、workbook.xml は `bookViews` の `activeTab="2"` を持つ）。`/api/events` を聞きながら `XCEL_PORT=<port> xcel add-sheet sheets.xlsx New`、`xcel rename-sheet sheets.xlsx '空白 入り' 'Sp 2'`、`xcel delete-sheet sheets.xlsx Data` を打つ。返事と同じ JSON の `event: sheets` が届き、`GET /api/book` の `sheets` が変わる
  - 値と式は `GET /api/cells?name=<シート>&r=0&c=0`（表示の文字）と `GET /api/cell?name=<シート>&at=A1`（`input`）で見る。`/api/cell` のシートの引数は `name`（`sheet=` は無視され、1 枚目のシートを返す）。名前の変更では `input` のシートの名前だけが変わり、表示の文字は変わらない。削除では指していた式が `#REF!` になり、変わったセルの数が返事の `changed` に合う（名前の定義 `SpB` を通して読む Calc の A9 も入る）
  - 保存: `xcel save` の後に `unzip -p sheets.xlsx xl/workbook.xml` で `<sheets>`、`definedNames` の `localSheetId`（消したシートより後ろは 1 つ詰まり、消したシートだけの名前は消える）、`activeTab` を見て、`xl/_rels/workbook.xml.rels` と `'\[Content_Types\].xml'`（unzip には `[` を逃がして渡す）、`unzip -l` で部品の足し外しを見る。xcel-serve を起動し直して `GET /api/book` と値が保存の前と同じ。何も変えない保存は `cmp` で元と同じ
  - 名前を変えて行を足すなどを混ぜたときは、save の前と起動し直した後の `/api/cell` と `/api/cells` を比べ、`xcel read` で式を見る
  - 断る例: 名前の決まり違反（`a/b`、32 文字、`'abc`、大文字小文字を問わない `History` など）、同じ名前（大文字小文字を区別しない）、無いシート、最後の見えるシート（Data を隠したブックで、見える 2 枚を消す）、`POST /api/comments` でコメントを付けたシート。終了コード 1、標準エラーに `{"error"}`、`version` は上がらない
  - 画面のタブ: `sheets.xlsx` を開き `resize 1280 800`。タブは `#tabs > [role=tab]`（`aria-selected` が今のシート。`run-code` で `page.locator("#tabs > [role=tab]", { hasText: /^Calc$/ })` で引く）、「+」は `#sheet-add`、メニューは `#tab-menu`（`[data-act=rename]`、`[data-act=delete]`）、確認は `#sheet-dialog`（`button[value=delete]` と既定の focus の「やめる」）、名前の欄は `#tabs > input.tab-rename`。送った本文は「コメントのパネル」の fetch を包む init script（`window.__wrapped` で 1 回だけ包む）の `window.__posts` で読み、focus は `document.activeElement` の id か class で見る
  - 「+」: 2 回押すと `/api/sheets/add` に `Sheet4`、`Sheet5` が送られ、末尾に足したタブが選ばれる。`POST /api/sheets/rename {"sheet":"Data","name":"SHEET6"}` の後の「+」は `Sheet7`（大文字小文字を問わず避ける）
  - 名前の変更: タブの `dblclick()`（mousedown の 2 回目で決める）か、タブに focus して F2 で欄になる。`Meta+a` の後に打って Enter。今のシートを変えても `#addr` と `scrollTop`、`scrollLeft` は残る。`renamed`（Renamed がある）は 409、`a/b` と空は 400 で、`#status` に理由、欄は打った文字のまま開き直す。Esc は元の名前に戻し、タブへ focus。欄の外（格子）を押すと送り、断られたら欄を開き直さず元の名前に戻る。欄を開いたまま `POST /api/sheets/add` を送っても、欄と打った文字は残る
  - メニュー: 右クリック（`click({ button: "right" })`）か、タブに focus して Shift+F10。Shift+F10 は「名前を変える」に focus が入り、ArrowDown で「削除」、もう一度で戻る。Esc はどちらで開いても閉じる。メニューの外を押しても閉じる。「削除」で `#sheet-dialog` が開き、Enter（やめる）でタブへ focus が戻る。消すと格子（`editor`）へ。今のシート（2 番目）を消すと、同じ位置のシートが開き、`#s=` も変わる。見えるシートを 1 枚まで消してから最後を消すと 409 と `#status`。`make_comment_book.py` の `cb.xlsx` で Two を消すと「コメントのあるシート Two の名前の変更と削除は、まだできない」
  - ほかからの変更: Data の C3 を選んで `scrollTop = 40` にし、`xcel add-sheet`、`xcel rename-sheet sheets.xlsx Calc Calc2`、curl の `/api/sheets/delete` を打つと、タブが変わり、`#addr`、`scrollTop`、`/api/sheet?name=Data` の取得の数は変わらない。開く途中のシートは、init script に `window.__delay`（`/api/sheet?name=Calc`）で 3 秒遅らせる口を足し、Calc を押してすぐ今のシートを消すと、Calc が開く。xcel-serve を起動し直すと、つなぎ直した後にタブがファイルの並びに戻る
  - 元に戻す: 画面で Data の C3 に打った後に `xcel rename-sheet sheets.xlsx Data Data9` を打ち、Cmd+Z で `/api/set` が `Data9` に送られ、`GET /api/cell?name=Data9&at=C3` の `input` が空。ほかのシートに打ってから、そのシートを `xcel delete-sheet` で消すと、`#status` に「シートが消されたので、そのシートに書いた 1 件の操作を元に戻せなくなった」
  - 狭い幅: `setViewportSize({ width: 390, height: 800 })` で、`#sheet-add` の左が最後のタブの右と同じ。タブを 6 枚にすると、タブが横に流れ「+」は `#tabs-wrap` の右端に残り、`document.documentElement.scrollWidth` は 390 のまま
  - 能力の確かめのブックは、複製で 1 枚目の名前を変えて保存と、1 枚目以外を消して保存を別々に行い、部品の足し外し、`xcel read` の式と値の違い、`xcel resave` の `same`、開き直した後の `/api/cells` を件数と真偽だけで比べる
- 3D 参照: `python3 -I .claude/skills/verify/make_3d_book.py <スクラッチ>/work` で `3d.xlsx`（Jan、Feb、Mar、Apr。A1 に 1..4、B1 に 10..40、名前 `Tot` が `Feb:Apr!$A$1`、Jan!C1 が `=SUM(Tot)`）を作って開く。`XCEL_PORT=<port> xcel set 3d.xlsx --sheet Jan D1 '=SUM(Feb:Apr!A1)'` の返事の `written[].after.formula` と `cells[].text`（9）を見て、`xcel set 3d.xlsx --sheet Mar A1 30`、`xcel delete-sheet 3d.xlsx Mar`、`xcel rename-sheet 3d.xlsx Apr 'Last S'`、`xcel delete-sheet 3d.xlsx Feb` の後に `GET /api/cell?name=Jan&at=D1` の `input` と `GET /api/cells?name=Jan&r=0&c=0` の値を見る。`xcel save` の後に `unzip -p 3d.xlsx xl/workbook.xml | rg -o '<definedNames>.*</definedNames>'` と `xl/worksheets/sheet1.xml` の `<f>` で綴りを見る
  - シート名をセルの番地に見える名前（`S2`、`S4`）にしない。`S2:S4!A1` は `S2`（今のシートのセル）から `'S4'!A1` への範囲と読まれ、3D 参照にならない。番地に見える名前の 3D 参照は `'S2:S4'!A1` と引用して書く
- 人の変更: 画面でセルを直すと `xcel changes <ブック>` に `before` と `after` が出る。`xcel set` で書いたセルは出ない。画面で書いて元に戻したセルも出ない
- 切れた SSE: SSE を 2 本つなぎ、1 本の curl を kill してから POST を送っても、返事が返り、残りの 1 本に change が届く（以前は返事が無く接続が切られていた）
- 画面: `playwright-cli -s=xcel open <URL>` で開き、`resize 1440 900`。`playwright-cli` は今のフォルダに `.playwright-cli/`（トークン入りの URL が載るログ）を書き、セッションもそのフォルダに結び付く。リポジトリの直下でなく、スクラッチのフォルダで打つ。screenshot で次を見る。サーバーを起動し直した後や、ビルドし直した後は、`goto <URL>` の後に `reload` も打つ。URL が `#` の後だけ違う `goto` はページを読み込み直さず、古い `app.js` が動き続ける。マウスの移動は `mousemove`（`mouse-move` は何も起きず、エラーも出ない）。`playwright-cli mousewheel` は、`--help` の順と違い、1 つめの数が縦、2 つめが横に効く。負の数は `mousewheel -- -9000 0` と `--` の後に書く。続けて打つと前のスクロールが効く前に次が届くことがあるので、間に `sleep 0.5` を置き、`scrollTop` を読んで確かめる
  - 上の帯にファイル名とシートのタブ。非表示のシートはタブに出ない。タブを押すか、左右の矢印で切り替わる
  - 固定した行と列、列の幅、行の高さ、非表示の列
  - `--demo` の 10 行ごと（4、14、24 …行目）の長いメモが右の空いたセルへはみ出し、はみ出した先に縦の罫線が無い
  - 条件付き書式の塗り（`--demo` は開始と終了の日の間）。塗ったセルの間に罫線が無い
  - 幅に収まらない数と日付は `###`
  - 結合セル（能力の確かめのブックの見出し）が 1 つのセルとして描かれる
  - セルを押すと緑の枠が付き、数式バーに番地と中身（式は `=` 付き）が出る。矢印、Enter、Tab で動き、見えない所へ出るとスクロールする
  - キーだけで帯へ出られる: 格子で F6 を押すと選んでいるタブへ、Tab で数式バー、もう一度 Tab で格子へ戻る。数式バーは打つまで編集にならない（Tab で通り抜けてもセルは動かない）
  - 文字を打つとセルの上で編集が始まり、Enter で確定して下へ、Tab で右へ、Esc で取り消す。F2 とダブルクリックは今の中身から直す。数式バーを押しても直せる。Delete で消える
  - Cmd+Z（Ctrl+Z）で元に戻し、Cmd+Shift+Z でやり直す。画面で書いた後に `xcel set` で同じセルを書いてから Cmd+Z を押すと、戻さずに帯に「ほかで変わったので、変えなかったセル」が出る
  - 日本語の入力: playwright の `keyboard.type` は変換を通らない。変換は手で確かめるか、`compositionstart` を出して editor が見える形になるかだけを見る
- 範囲の選択と行の編集: `python3 -I .claude/skills/verify/make_comment_book.py <スクラッチ>/work cb` で、2 シート（One は A1:F12 に値、B6:C7 が結合。Two は A1:D6）の `cb.xlsx` とコメントの `cb.xlsx.xcel.json` を作り、`resize 1280 800` で開く。One の列の中心の x は A 78、B 142、C 206、D 270、E 334、F 398、行 r の y は 112 + (r-1)*20。Shift を押しながら押すは `keydown Shift`、押す、`keyup Shift`。ドラッグは `mousedown`、`mousemove` を 2 回、`mouseup`
  - 範囲: B3 から Shift+→→↓↓ で `#addr` が `B3:D5`、範囲は薄く塗られ、B3 だけ白い。数式バーは B3 の中身のまま。A5 から Shift+→↓ で結合に掛かると `A5:C7` に広がる。D9:F11 をドラッグして Delete で 9 個が消え、Cmd+Z の 1 回で全部戻る。範囲で打った文字は打つ先のセルにだけ入る
  - 範囲の中の Enter と Tab: B3 から Shift+→→↓↓ で B3:D5 を選び、打って Enter を押すと、範囲は残り、打つ先が B4、B5、C3 と列の中を下へ進み、D5 の次は B3 に戻る。Tab は行の中を右へ、Shift を付けると逆に回る。結合 B6:C7 を含む A5:C7 では、結合の左上の B6 だけに止まる。打つ先は `#input` の値で読む。矢印キーで 1 つのセルに戻る。D8:E8 を D8 から選んで Tab を押すと、番地の右の `#cell-comment` が E8 の「届いていない」に変わる
  - 行の編集: `POST /api/rows/insert`、`/api/rows/delete`（本文 `{"sheet":"One","at":0 から数えた行,"count"}`）を curl で送る。格子、結合、コメントの印、選んだセルがずれ、`/api/comments` の取得が 1 増える。挿入の前に画面で書いたセルも Cmd+Z で戻る。範囲が全部消えたコメントは返事の `comments_removed` に出て、帯の件数から消える。編集中のセルの行を消すと編集が止まる。編集中のセルより上の行を消すか足すと、editor と `#addr` がずれた先へ動く（B10 で打っている途中に 2 行目を消すと B9）。画面で D10 に打って Enter の後に `{"sheet":"One","at":9,"count":1}` で消すと、`#status` に「行か列が消えたので、消えたセルを含む元に戻すの操作を 1 件捨てた」が出て、続く Cmd+Z は何も送らない
  - 保存せずに起動し直す: 行を挿入し（例 `{"sheet":"One","at":6,"count":1}`）、足した行に `POST /api/comments`（`{"sheet":"One","range":"D7","text":…}`）でコメントを書く。`GET /api/comments` はずれた番地（D7）、ディスクの `cb.xlsx.xcel.json` は xlsx の番地で、足した行にだけあるコメントは前の行に寄って `"snapped": true`（D1）。xcel-serve を kill して同じブックで起動し直すと、`/api/comments` もディスクの番地に戻る。画面はつなぎ直して `/api/sheet` を取り直し、結合 B6:C7 が元の位置に描かれる。保存していない削除で縮んだ範囲（B2:C3 から 2 行目を消すと B3:C3）は、起動し直しても縮んだまま
  - 式の元に戻す: `xcel set cb.xlsx --sheet One A5 =A1` の後に、画面で A5 に 3 を打ち、`{"at":0,"count":1}` で挿入してから Cmd+Z を押すと、A6 に `=A2` が入る（`GET /api/cell?name=One&at=A6` の `input`）
- コピーと貼り付け: `run-code` の中で `await page.context().grantPermissions(["clipboard-read", "clipboard-write"])` を打ってから `page.keyboard.press("Meta+c")`、`Meta+x`、`Meta+v` を押す（headless でも `#editor` に copy、cut、paste が届く）。クリップボードは `navigator.clipboard.read()` の `text/plain` と `text/html` で読み、ほかのアプリの文字は `navigator.clipboard.writeText("10\t=1+2\tabc\r\n2026/12/5\t007\t\r\n")` で入れる。値と書式は `GET /api/cell?name=<シート>&at=<番地>` の `input` と `format`、表示の文字は `GET /api/range?name=<シート>&range=E14:F14` の `rows[][].text` で見る
  - 前提のセル: `sheets.xlsx` の Data に `xcel set sheets.xlsx --sheet Data C1 '=A1*2'`、`D1 '=$A$1+A2'`、`G5 '=G1'` を打ち、タブと改行と `"` を含む文字は `/api/set` に `{"sheet":"Data","cells":[{"at":"A4","value":"a\tb"},{"at":"B4","value":"line1\nline2"},{"at":"C4","value":"say \"hi\""}]}` を送る。列はどれも 64px、行は 20px なので、0 から数えた列 c、1 から数えた行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20(r-1) + 10。開いたときに Calc が選ばれていることがあるので、先に Data のタブを押す
  - ⌘C: A1:D4 の `text/plain` は `1\t21\t2\t3\r\n…"a\tb"\t"line1\nline2"\t"say ""hi"""\t\r\n`、`text/html` の `table[data-xcel]` に `"range":"A1:D4"` とブックのパス。範囲に点線が出て、Esc で消える。点線は選択の枠と重なるので、コピーした後に別のセルを押して撮る
  - ⌘V: C1:D1 を C5 へ貼ると `=A5*2` と `=$A$1+A6`、G5（`=G1`）を G2 へ貼ると `=#REF!`。A1:A2 を H1:H6 へ貼ると 3 回敷き詰め、H8:I10（倍でない）へ貼ると H8:H9 だけで、`#addr` が貼った範囲になる。Cmd+Z の 1 回で戻り、`GET /api/book` の `version` は 1 だけ上がる。書式は `styled.xlsx` で見る（`xcel format styled.xlsx B2 --bold --fill '#FFFF00' --align center` と `xcel set styled.xlsx B2 xyz` の後に、B2 を D12 へ貼ると `format` が同じ。列の中心 x は「書式の帯（画面）」と同じ）。`sheets.xlsx` は styles.xml を持たないので書式を確かめられない
  - ⌘X: 同じブックの中の切り取りの貼り付けは `POST /api/move` を 1 回送る（`/api/set` は送らない）。C5:D5 を C8 へ貼ると、元は空で、動かした式はずれず、ほかのセルから C5 を指す式は C8 を指す。選択は C8:D8。Cmd+Z の 1 回で戻り（本文は返事の `undo` に `client` を足したもの）、Cmd+Shift+Z でやり直る。もう一度 Cmd+V を押すと `#status` に「切り取った範囲は 1 回だけ…」。切り取りは敷き詰めない（B2 を切り取って F12:F14 に貼ると F12 だけ）。別のシートへの貼り付けも 1 回の移動。結合の一部を動かすと 409 で断られ、何も変わらない。動かした後に、戻す先（元の範囲）へ CLI で書いてから Cmd+Z を押すと、`#status` に「移動を戻せなかった（409）: 移す先の … が、この本文を作った後に変わった…」。切り取った後に、ほかから行を足すか範囲を動かすと、点線が消え、Cmd+V で「切り取った範囲は 1 回だけ…」と断られる。ほかの画面（別のタブ）でも、`event: move` で値と結合が取り直される
  - 断り: `xcel merge sheets.xlsx --sheet Data K1:L2` の後に A1:B1 を J2 へ貼る、`xcel set sheets.xlsx --sheet Data XFC1 edge` の後に `scrollLeft = scrollWidth` で XFD3 を押して A1:B1 を貼る。どちらも `#status` に理由が出て、`version` は上がらない。`#status` は格子の右上に重なって出て、その下のセルを押せなくするので、右端は 1 行目でなく 3 行目を押す。上限は `--demo` で「範囲を消す上限」と同じ広い範囲を選び、Cmd+V で「…貼る範囲を小さく選び直す」、Cmd+C で「コピーできない…」
  - 編集中: A1 で F2、`Meta+a`、`Meta+c` でクリップボードは `1`、End、`Meta+v` で `#editor` が `11` になり、`/api/set` は送られない。Esc で A1 は 1 のまま
- 検索と置換: `python3 -I .claude/skills/verify/make_find_book.py <スクラッチ>/work` で `find.xlsx` と `find.orig.xlsx` を作る（S に Apple、apple pie、APPLE、pineapple、遠い A300 の apple far と、`=UPPER(A2)`、`=B2*2`、`=CONCAT("app","le")`。T に apple。件数はスクリプトの頭にある）。`xcel-serve` で開き `resize 1280 800`。列はどれも 64px、行は 20px で、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10
  - API: `GET /api/find?name=S&q=apple` の `hits[].at` は行の順に A1 B1 A2 A3 A4 B4 A300、`&case=1` で A2 A4 B4 A300、`&whole=1` で A1 A3 B4、`&in=formulas` で A 列の 5 件。`q` 無しと空、`in=bogus`、`case=2` は 400、無いシートは 404。`POST /api/set` で書いて保存していない値と、再計算した下流の値も見つかる
  - CLI: `xcel find <ブック> apple [--sheet S] [--formulas] [--case] [--whole]` はファイルを読む（保存していない書き込みは出ない）。`--sheet` を省くと T の A1 も出る。無いシートと引数の誤りは終了コード 1 と `{"error"}`
  - 画面: 格子で `Meta+f` か `Control+f` で `#find` が開き `#find-q` に focus、Esc で閉じて `editor` へ戻る。F6 から apple で Enter を押すと `#addr` が A300（`scrollTop` が増える）、A1、B1 … と行の順に回り、`#find-count` は「i / 7 件」。Shift+Enter で前。`#find-case`、`#find-whole`、`#find-in [data-in=formulas]` で件数が変わる。打つと 150ms 待ってから数える（`performance.getEntriesByType("resource")` の `/api/find?` の数で見る）。Enter で選んだセルが面に重なると `#find` に class `low` が付いて格子の下の端へ移り、重ならないセルで外れる（1280 では `xcel set` で N3 に apple を書いて見る。600 では A 列も面の左端に掛かるので、A 列の上のほうでは low のまま）。編集中（F2 の後）の `Meta+f` は開かない（`Control+h` は文字を 1 つ消す）。`xcel hide-rows find.xlsx --sheet S 2` と `hide-cols find.xlsx --sheet S B` の後は、Enter が A300、A1、A3、A4 と回り、隠れた A2、B1、B4 を選ばない（数は「i / 7 件」のまま）
  - 置換: 格子で `Control+h` か `Meta+h`（headless の chromium ではどちらもページに届く）で `#find-replace-row` が出て、`#find-in [data-in=values]` が `aria-disabled="true"` になり式で探す。`#find-replace` は、選んだセルが合わなければ次を選ぶだけ、合えば `/api/set` を 1 回送って次へ。`#find-replace-all` は `/api/set` が 1 回で `#status` に「N セルを置換した」。直後にボタンの上で `Meta+z` を押すと `/api/set` が 1 回で全部が戻り、`Meta+Shift+z` でやり直す。`#find-with` と `#find-q` の中の `Meta+z` はブラウザの文字の取り消しで、セルは変わらない。値は `GET /api/cell?name=S&at=A1` の `input` で見る
  - 送った POST は `run-code` の中で `page.on("request", …)` で数え、終わったら `page.off`。`run-code` の中では `URL` が定義されておらず、`page.on` の受け手で例外が出ると playwright-cli のセッションごと閉じる。パスは `r.url().replace(/^https?:\/\/[^/]+/, "")`、`page.request.get` には `page.url().split("#")[0]` から作った絶対の URL を渡す
  - 点線（コピーと切り取り）: D8 を ⌘C の後に F12 を押し、`#grid` の `getImageData` で D8 の上の辺の色の付いた画素を数える（点線があれば 70 ほど、無ければ 0）。`xcel format <ブック> --sheet S H20 --bold` と `xcel set` では残り、`xcel insert-rows`、`xcel move`、`xcel add-sheet` で 0 になる
  - 点線を捨てた後の ⌘V: B3（`=B2*2`）を ⌘C し、`xcel insert-rows <ブック> --sheet S 1` の後に D2 へ ⌘V すると、コピーしたときの文字 `10` が入り、`performance.getEntriesByType("resource")` の `/api/range?` は増えない。⌘C の後に Esc で点線を消してから貼っても同じ。行の編集が無ければ `=D1*2` が入り、`/api/range?` が 1 増える。⌘X の後に行を足して貼ると `#status` に「切り取った範囲は 1 回だけ…」
  - 別の画面のコピーと版: `--demo`（`GET /api/book` の `path` が null）では、別の画面のコピーも同じ画面のコピーも、必ずタブ区切りで貼り、`/api/range?…&base=` を送らない。式と書式の写しと版の確かめは、`styled.xlsx` のようにファイルから開いたブックで見る。F2:G3（G に式）を ⌘C し、ページを読み込み直してから `POST /api/rows/insert {"sheet":"S","at":0,"count":1}` を送って J5 へ ⌘V すると、`/api/range?…&base=<コピーしたときの版>` が 409 になり、J5:K6 に文字（式でない値）が入る。`#status` には「コピーした後に行か列がずれたので、コピーしたときの文字で貼った（式と書式は写さない）」が残る。⌘C の後にサーバーを起動し直すと 400 になり、「コピーした後にブックを開き直したので、…」が残る。行の編集が無ければ 200 で、式と太字が写る
  - 出てすぐ消える文言は、`context.addInitScript` で `#status` に MutationObserver を付け、移り変わりを `window.__st` に残して読む。貼った後の `textContent` だけを見ると、書き込みの返事で消えた文言を取りこぼす
- 隠れた行と列、オートフィルター（画面）: `python3 -I .claude/skills/verify/make_hidden_book.py <スクラッチ>/work` で `hidden.xlsx` と `hidden.orig.xlsx` を作る（S の A1:F10 に値、B 列は 東 と 西 が交互、H1 に `=SUBTOTAL(103,A1:A10)`、T の A5 に `=SUBTOTAL(103,S!A1:A10)`。どちらも 10）。開いて `resize 1280 800`
  - 画面を開いたまま `XCEL_PORT=<port> xcel hide-rows hidden.xlsx --sheet S 3:5` と `hide-cols hidden.xlsx --sheet S C:D` を打つ。格子の 3 つ目に見える行（top + 22 + 50）を押すと `#addr` が A6、3 つ目に見える列（left + 46 + 160）を押すと E1、`#spacer` の高さが 60、幅が 128 減る。見出しの境の印は `#grid` の `getImageData` で `#8a8a8a`（138）の画素を数える（B|E の境は x 46 + 128 の ±3、2|6 の境は y 22 + 40 の ±3）。`show-rows`、`show-cols` で元の大きさに戻り、印は 0
  - SUBTOTAL: 隠した後の H1 の表示は `GET /api/range?name=S&range=H1` の `rows[0][0].text`（`/api/cell` は値を返さない）と screenshot で見る。T を開いたまま S の行を隠すか見せると、T の A5 の表示が変わり、`/api/cells?` が増えて `/api/sheet?` は増えない
  - オートフィルター: `xcel filter hidden.xlsx --sheet S '{"range":"A1:B10","columns":[{"col":"B","values":["東"]}]}'` で西の 3、5、7、9 行が詰まり（3 つ目に見える行は A4、H1 は 6）、`xcel filter hidden.xlsx --sheet S --clear` で戻る
  - 点線: D8 を ⌘C した後に `hide-rows` を打っても点線は残る（詰まった先の行で数える）
  - ▼ のメニュー: `python3 -I .claude/skills/verify/make_filter_book.py <スクラッチ>/work` で `filter.xlsx`（S の A に 1..9、B に 東 と 西、6 行目の B だけ空）と、A 列に解釈しない条件（top10）を持つ `locked.xlsx` を作る。`filter.xlsx` を開き、`xcel filter filter.xlsx --sheet S '{"range":"A1:B10","columns":[]}'` で A1 と B1 に ▼ が出る。▼ は見出しのセルの右下の 16px で、0 から数えた列 c の ▼ の中心は `#scroller` の left + 46 + 64c + 55、top + 33。メニューは `#filter-menu`（`#filter-kind [data-kind=values|custom]`、`#filter-all`、`#filter-list input`、`#filter-op1`、`#filter-v1`、`#filter-join [data-all]`、`#filter-ok`、`#filter-clear`、`#filter-cancel`、`#filter-error`）。判定は `GET /api/sheet?name=S` の `hidden_rows`（0 から数えた行）と `filter`、送った本文は `page.on("request")` で読む。チェックボックスは `page.locator("#filter-list input")` の `check()` と `uncheck()` で操作する（`#filter-all` は途中の状態から押すと全部を外す）
  - event が届く前の操作（▼ の OK の 409 など）: `run-code` で `await page.route("**/api/events*", r => r.abort()); await page.reload();` を打って SSE を止める。帯に「サーバーとつながっていない…」も出る。戻すときは `page.unroute("**/api/events*")` の後に `reload`
  - `locked.xlsx` は別のポートで開く。▼ は灰色で、押すと POST を送らず `#status` に「このフィルターは xcel が解釈しない条件…」
- 見出しで丸ごと選ぶ、右クリックのメニュー、並べ替え（画面）: `make_filter_book.py` の `filter.xlsx` を開き `resize 1280 800`。行 r の見出しは `#scroller` の left + 20、top + 22 + 20(r-1) + 10、0 から数えた列 c の見出しは left + 46 + 64c + 32、top + 10。押すと `#addr` が格子の描く範囲の全部（`A3:AC3`、`B1:B210`）になる。Shift を押しながら押すかドラッグで広がる
  - メニューは `#line-menu` の `[data-act]`（行と列は insert、delete、hide、show、size。セルは sort-asc、sort-desc）。右クリックは `page.mouse.click(x, y, { button: "right" })`。見出しの dialog は `#size-dialog`（`#size-dialog-value`、`button[value=ok]`）。値は `/api/range?name=S&range=A1:C10` の `text`、隠れと大きさは `/api/sheet` の `hidden_rows`、`row_heights`、`col_widths` で見る
  - 並べ替え: B2 を押して Shift で A6（打つ先は B）、範囲の中を右クリックして「昇順に並べる」で `/api/sort` に `{"range":"A2:B6","keys":[{"col":"B","order":"asc"}]}`。1 つのセルはオートフィルターの範囲の中なら見出しを除いて並べ、外なら `#status` に「並べる行の範囲を選んでから並べ替える」。▼ のメニューは `#filter-asc`、`#filter-desc`
  - メニューの項目を押した後は focus が body に落ちる版がある。⌘Z を見る前に `document.activeElement` を確かめる
  - 行と列の操作の ⌘Z: 挿入、隠す、高さと幅（dialog、境のドラッグ、ダブルクリック）は ⌘Z で戻り、⌘⇧Z でやり直す。挿入の戻しは `/api/rows/delete`、隠すの戻しは `/api/rows/hidden` を送る。CLI で 3:5 を先に隠してから 2:6 を隠して ⌘Z すると `hidden_rows` は `[2,3,4]` に戻る。挿入の後に `xcel insert-rows … --sheet S 1` を打ってから ⌘Z すると、何も送らず `#status` に文が出る。削除は歩にならず、削除の後の ⌘Z は前の歩だけを戻す
- フィルのハンドル: `make_style_book.py` の `styled.xlsx`（A:L は 89px、M から 64px）を開き `resize 1280 1000`。元のセルは `XCEL_PORT=<port> xcel set styled.xlsx <番地> <値>` で書く（`2026/12/5` は日付の形式になり、`/api/range` に `date: true` が付く）。A20:L20 に 5、2026/12/5、Mon、MON、月、1月、第4四半期、Item1、Item09、abc、TRUE、`=M20` を、A26:D27 に 1/3、0.1/0.2、Mon/Wed、1/a を置き、`xcel format styled.xlsx A20 --bold --fill '#FFFF00'` で書式を付ける。ハンドルは選んだ範囲の右下の角（列の右端、行の下端）で、`page.mouse.move` で乗ると `#scroller` の `style.cursor` が `crosshair`。`mouse.down`、`move` を 2 回、`mouse.up` で引く。送った本文は init script の `window.__reqs` で読む
  - A20:L20 を L23 まで下へ引くと、`/api/set` が 1 回だけ送られる。21〜23 行は 5、12/6〜12/8、Tue、TUE、火、2月、第1四半期、Item2、Item10、abc、TRUE、`=M21` などになり、A22 の `format` は A20 と同じ。`#addr` は A20:L23、数式バーは A20 の中身。⌘Z 1 回で全部空に戻る。A26:D27 を 30 行まで引くと 5,7,9、0.3（`/api/range` の `value` が 0.3 ちょうど）、Fri,Sun,Tue、1,a,1。A33:A34（1,3）を上へ引くと -1、-3、F39:G39（5,3）を左へ引くと 7、9。B20:C20 を上へ引くと 12/4、Sun
  - 向き: 右へ 2 列、下へ 2 行のように同じ数だけ動かすと縦。元の中で離すと何も送らない。編集中は四角が描かれず、カーソルも変わらない
  - 結合: `merge.xlsx` で A8 を B8 へ、B5 を B10 へ、結合 B8:C9 を 11 行へ引くと、何も送らず `#status` に「フィルできない。結合したセルを含む範囲は、まだ引けない」
  - 入力規則: `valid.xlsx` の A3 に `/api/set` で「無い」を書き、C3 まで右へ引くと、B3 に書かれ、dialog も `/api/validate` も無い
  - 断る、やめる: 引いている途中の Esc で破線が消え、離しても送らない。`page.route('**/api/set', …409…)` で引くと `#status` に「書けなかった（409）…」が出て、選択は元の範囲のまま。`xcel set` は読めない式を断るので、`<f>SUM((</f>` を A1 に持つブックを python3 の zipfile で作り、A1 を引くと送らず `#status` に「フィルできない。A1 の式を読めないので、ずらせない」。`ID1234567890123456`（16 桁）は同じ文字を写し、`ID123456789012345`（15 桁）は 1 ずつ伸びる
  - 固定: `make_freeze_book.py` の `fz.xlsx` で C3:D4 を選び、`scrollTop = 65`（角が固定の 1 行目の下）か `scrollLeft = 200`（固定の A 列の下）にすると、四角は描かれず、角の位置でカーソルが変わらない。そこを押すとセルを選び、何も送らない
- 入力規則の ▼ と断り: `python3 -I .claude/skills/verify/make_validation_book.py <スクラッチ>/vb` の `valid.xlsx` を開き `resize 1280 800`（規則の一覧はスクリプトの頭にある）。列はどれも 64px、行は 20px で、0 から数えた列 c、1 から数えた行 r のセルの中心は x 78 + 64c、y 112 + 20(r-1)。セルを空にするのは `/api/set` の `"value": null`（`""` は空の文字が入り、数式バーに `'` が出る）
  - API: `GET /api/cell?name=V&at=B3` の `validation` が `xcel validations valid.xlsx --sheet V` の同じ規則と同じ形、A3 には欄が無い。`GET /api/validate?name=V&at=B3&input=<URL エンコードした文字>` は合えば `{"ok":true}`、合わなければ `{"ok":false,"rule"}`、無いシート 404、読めない at 400。呼んでも `/api/book` の `version` は変わらない
  - ▼: B3 を押すと `#dd-btn` がセルの右（x 174、幅 16）に出る。`page.click("#dd-btn")` か Alt+ArrowDown で `#dd-list`（role=listbox）が開き、option の `aria-selected` は今の値（B2 の「着手」）だけ true。↑↓ Home End で focus が移り、Enter か押すと書いて閉じ、`#addr` は同じセル。「1」は数で書かれ、`/api/cells` の flags が 20（右寄せの数）。Esc と外を押すと版が変わらない。C 列は a、2.5、b。A、D、E 列は ▼ が出ない（F 列は出る）
  - 断り: 打って Enter の後の `#rule-dialog` の `open`、`#rule-dialog-title`、`#rule-dialog-text`、`#rule-dialog-actions button` を読む。B3 に「無い」は 状態／一覧から選ぶ／再試行・キャンセル、C3 に「zz」は 入力規則／…続けますか？／はい・いいえ・キャンセル、D3 に 20 は OK・キャンセル。再試行といいえは `#editor` が `editing` で値は打った文字、`selectionStart` 0 から `selectionEnd` が文字の長さ。D3 に 5、F3 に zz、B3 に 完了 は dialog が出ない。init script で GET も記録し（`window.__reqs.push([(o && o.method) || "GET", String(u), o && o.body])`）、A3 に打っても `/api/validate` が無いこと、貼り付け、Delete、⌘Z、⌘⇧Z でも無いことを見る。dialog をマウスで答えた後に、続けて打った文字が届くかも見る（キーで答えたときと分けて確かめる）
  - ほかからの変更: B3 を選んだまま `XCEL_PORT=<port> xcel set-validation valid.xlsx --sheet V --index 0 '{"ranges":["B2:B6"],"type":"list","source":"\"甲,乙\""}'` で一覧が 甲、乙 に変わり、`/api/cell?name=V&at=B3` を取り直す。一覧を開いたまま打つと、一覧が閉じた後の `document.activeElement` も見る
  - 見た目: 一覧は 390x300 の B6 で上へ開き、窓に収まる。B3 を選んで `scrollTop` を 50、100 にしたときと、B5 で長い文字を打っている間に、▼ が列の見出し、数式バー、打っている文字に重ならないかを screenshot で見る
  - 確かめている間: `/api/validate` を遅らせるのは、fetch を包む init script の `window.__delay`（`page.route` で待つと、セッションごと閉じる）。B3 に「無い」を打って Enter、すぐ B4 を押して「x」を打つと、B4 は書かれず、dialog の答えの後の `#addr` は B3。`page.route('**/api/validate?**', r => r.fulfill({status: 500, body: "{}"}))` では dialog を出さずに書き、`#status` に「入力規則を確かめられなかった: （500）」が残る。A3 で打ち始めてから `xcel set-validation valid.xlsx --sheet V '{"ranges":["A2:A6"],"type":"list","source":"\"p,q\""}'` で規則を足し、Enter で `/api/validate` が呼ばれて dialog が出る
- リンク（HYPERLINK の式）: `python3 -I .claude/skills/verify/make_link_book.py <スクラッチ>/work` で `link.xlsx`（One の A1 https、A2 mailto、A3 `#Two!C5`、A4 javascript:、A5 URL の文字だけ、A6 隠れたシート Hid、A7 `#two!B9000`、A8 `#D2`。Two と隠れた Hid）を作り、`resize 1280 800`。列はどれも 64px、行は 20px で、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10。開いたときに Two が選ばれていることがあるので、先に One のタブを押す
  - API: `GET /api/cell?name=One&at=A1` の `link` が評価した行き先。A5（文字だけ）には無い
  - 画面: `context.addInitScript` で `window.open` と `HTMLAnchorElement.prototype.click` を包んで呼ばれた URL を `window.__opened` に残し、`reload` してから押す。⌘ は `keyboard.down("Meta")`、押す、`keyboard.up("Meta")`。⌘ 無しの押しは何も開かない。A1 は `window.open(url, "_blank")`、A2 は a 要素の click、A3 は Two のタブが選ばれ `#addr` が C5、A8 は One のまま D2、A7 は Two の格子の端（B201）へ寄る。A4 は `#status` に「javascript: のリンクは開かない…」、A6 は「…のシート（Hid）が無いか、隠れている」が出て、次にセルを押すと消える。B1 に打っている途中の ⌘-クリックは、打った文字を確定してから移る
- 範囲を消す上限: `--demo` で C2 を押し、`mousewheel 12000 0` と `mousewheel 0 3000` の後に Shift を押しながら右下を押す（C2:DG624 ほど）。Delete で帯（`#status`）に「消せるのは 10000 セルまで」が出て、版は変わらない
- 固定の境: `python3 -I .claude/skills/verify/make_freeze_book.py <スクラッチ>/work fz`（1 行と 1 列を固定したシート F、コメント C3、C5:E7、D12）。c2 を開き、`scrollLeft` を 124、`scrollTop` を 24 ほどにすると、C3 の三角と c2 の破線は固定の行と列の側に描かれず、境で切れる。screenshot を `sips` で切り出して見る
- xwb に貼る: `xcel table <book> --sheet One --range A1:F12 --as xwb` は `{"type","head","rows"}` だけを返し、ファイルの値を読む（`xcel set` で書いて保存していない値は `/api/table` にだけ出る）。xwb は既定のポート（4747）を会議で使っていることがあるので、`XWB_PORT=4891 ~/github.com/pomesaka/xwhiteboard/bin/xwb open <スクラッチ>/t.board.json --no-open` でスクラッチのボードを開き、docs/agent-guide.md の「xwb のボードに貼る」の例で貼る。`xwb ls`、`xwb check`、`xwb shot <board> <png>` で見て、終わったら `XWB_PORT=4891 xwb stop`
- 塊の取り方: `performance.getEntriesByType('resource')` で `/api/cells` の数を数える。開いた直後は見える塊だけ、スクロールして戻っても増えない、POST の後は見える塊の分だけ増える
- devicePixelRatio 2: `run-code` で CDP の `Emulation.setDeviceMetricsOverride`（`deviceScaleFactor: 2`）を送る。CSS の幅が変わらないので resize が起きず、次に描くまで canvas は 1 倍のまま。`scroller.scrollTop = 1` で描き直させてから、`canvas.width` が `scroller.clientWidth` の 2 倍かを見る。`playwright-cli screenshot` は 1 倍で撮るので、にじみは `eval '() => document.getElementById("grid").toDataURL("image/png")'` の出力を PNG に戻して見る
- 速さ: 1 フレームごとに scrollTop か scrollLeft を足しながら、requestAnimationFrame の間隔と `window.__xcel.draws`（1 回の描画の ms）を集める。読み込みは `window.__xcel` の `layout_ms`、`first_paint_ms`（形を取ってから最初の描画まで）、`cells_ready_ms`（見える塊がそろうまで）。サーバーのメモリは `ps -o rss= -p <PID>`
  - 手順は `.claude/skills/verify/perf/` の 3 つを `playwright-cli -s=<セッション> run-code "$(cat <ファイル>)"` で流す（どれも reload から始め、数と時間だけを返す）。`open.js` は開くのを 5 回（`cells_fetch` は見える塊の数。描く前に `#scroller` が中身の高さまで伸びると、全部の行の塊を取って増える）、`scroll.js` は縦 200px、横 300px ずつ 1 フレームごとに端まで行って戻り、33ms を超えたフレームの数、描画の ms、塊を取った数と重なりの無い数、`sweep.js` はシート全体を見て回った後の、GC の後のヒープ（塊を捨てる上限 `chunk_cap` が効いているか）
  - 2026-12-06 に、619 行 × 686 列の能力の確かめのブックを 1440x900 で測った値: 開くのは塊 2 個で 22〜31ms、スクロールは 33ms を超えるフレーム 0、描画は 1 回 7ms 以下、同じ塊の取り直し 0、見て回った後のヒープは 8.7MB（捨てる前は 49MB）。機械が混んでいると揺れるので `uptime` を添える

## コメントとチャネル

コメントは`--demo`では保存も届けもしないので、xlsx のファイルを開いて確かめる（中身の無い小さなブックで足りる）。

チャネル（`xcel channel`）は、`python3 -I scripts/channel-e2e.py`で確かめる（release でビルドしてから）。Claude Code と同じ順の JSON-RPC（`initialize`、`notifications/initialized`、`tools/list`）を打ち、画面の「送る」から知らせが届き、`reply`と`resolve`の道具で`/api/events`に`event: comment`が流れ、標準入力を閉じると終わるまでを 1 本で通す。`ok:`で始まる 1 行が出れば通った。チャネルがサーバーの届け先に加わるのは`notifications/initialized`を受けた後なので、手で打つときも`initialize`の後にその行を送る。

スクリプトが通さないことは、手で確かめる。

- `XCEL_CHANNEL_FORCE`を外すと、`xcel channels`の`listening`が`false`
- `xcel comments <book>`、`xcel reply <book> c1 本文`、`xcel resolve <book> c1`が通り、別のブックを渡すと断る
- チャネルを kill した直後に送ると、`xcel channels`が空で、返事は`sessions: 0`と`unsent: true`（サーバーは落ちない）。サーバーを起動し直すと、チャネルは 2 秒ほどでつなぎ直す
- 壊れた`<book>.xlsx.xcel.json`（`{"version":2}`）では、サーバーは起動を断り、ファイルを書き換えない

### コメントのパネル（画面）

`make_comment_book.py` の `cb.xlsx` を、チャネル無しで開く。コメントは c1 One B2:C3 返事あり、c2 One B3 返事待ち（B3 は c1 と重なる）、c3 One E8 届いていない、c4 Two A1 解決済み、c5 Two C4 返事あり。送った本文は、開く前に `run-code 'async page => { await page.addInitScript(() => { const f = window.fetch; window.__posts = []; window.fetch = (u, o) => { if (o && o.method === "POST") window.__posts.push([String(u), o.body]); return f(u, o); }; }); }'` を張って `reload` し、`window.__posts` で読む。

- 帯の `#comments-toggle` に返事あり 2、届いていない 1。C2、B3（白抜き）、E8 の右上に三角があり、Two の A1 には無い
- B2:C3 を選んで `press Meta+Alt+KeyM` で `#view-new` が開く。D4 を選び直すと `#new-title` が D4 になる。`#new-text` に打って `Meta+Enter` で、`/api/comments` の本文の range が D4、やりとりに「届いていない」と「送り直す」、帯の届いていないが 2。「送り直す」の本文は `{"id","text":""}`
- `XCEL_PORT=<port> xcel reply cb.xlsx <id> <文>` で、開いているやりとりに返事が出て、帯が変わる。一覧（`#list [data-id]`）の並びは変わらない
- 1 件のセル（E8）でアドレスの右の `#cell-comment` に状態が出て、押すとやりとり。2 件のセル（B3）は「2件」で、押すと「このシートだけ」の一覧
- やりとりの「解決にする」で一覧に戻り、`#undo` に「〈範囲〉を解決にした 元に戻す」、印が消える。「元に戻す」で `{"id","reopen":true}` が送られ、印が戻る。一覧から Two のコメントを押すと、タブが Two に替わる
- 編集中の `Meta+Alt+KeyM` と `Meta+Alt+Shift+KeyM` は何もしない。`Control+Alt+KeyM` は開く
- 失敗: `route '**/api/comments' --status 500 --body '{"error":"x"}'` で新しいコメントを送ると、`#new-error` に「送れなかった x」が出て文が残る。続けて書くは `**/api/comment/send` で同じ。`unroute` で外す。サーバーを kill すると `#panel-banner` に「返事を受け取れていない」が出て、送ると「xcel-serve とつながっていない」。`GET /api/comments` に 500 を返して `reload` すると、一覧の場所に「コメントを読み込めなかった」と「読み込み直す」。サーバーを止めたまま `reload` すると、画面そのものが読めないので、読み込めない場合はこの route で作る
- 幅: 1280 と 768 はパネルが格子の右に並ぶ（768 は 320px）。390 は下から出るシートで、格子の上に重なる（高さは 60dvh、低い画面では 26rem まで、85dvh を超えない）
- 狭い幅のやりとり: 返事を `xcel reply` で 3 つ足した c1 を 390x480 と 390x700 で開き、`#reply-form` の上端と、下までスクロールした `#thread-body` の最後の子の下端を比べる（下端が上端以下なら覆っていない）。639 以下は `#reply-form` が display:grid で、送るが書く欄の右に並ぶ。640 以上は flex で、送るは書く欄の下
- 1 セルを選ぶと、三角は選択の枠の上に描かれる。やりとりを開くと範囲に破線が出て、一覧に戻ると消える
- 送っている間の印: 返事を遅らせるには、上の fetch を包む init script に `if (window.__delay && String(u).includes(window.__delay)) return new Promise(r => setTimeout(r, 4000)).then(() => f(u, o));` を足し、`eval '() => { window.__delay = "/api/comment/resolve"; return 1; }'` を打つ。「解決にする」を押した直後に `#resolve` だけが `aria-busy="true"` で、`#reply-send` は付かない。`run-code` の `page.route` で `setTimeout` を待つ書き方は、セッションごと閉じたので使わない

## 入力規則と条件付き書式の規則

- 見本のブック（`@testbook.sample()`）をファイルにするには、スクラッチの写しに `cmd/mkbook` を足す。`moon.pkg` は `moonbitlang/async/fs`、`moonbitlang/core/env`、`pomesaka/xcel/src/testbook` を import し、`supported_targets = "-all+native"` と `pkgtype(kind: "executable")` にする。`main` で `@fs.create(@env.args()[1], allow_existing=true)` に `@testbook.sample()` を書き、`mkbook.exe <スクラッチ>/work/sample.xlsx` を打つ。リポジトリには足さない
- サーバーで規則を読む GET の口は、1 セルに掛かる入力規則を返す `GET /api/cell` の `validation` だけ。書いた後の状態は、返事の `rule`、`/api/cells` の塗り、`xcel save` の後の `xcel validations` と `xcel cf --rules` で見る
- `cf --rules` の規則をそのまま `set-cf --priority P` で送り返すと通り、version が上がらない
- `dxf` を残したまま `format` を変えると 400、`dxf: null` にすると通る。ファイルから読んだ dxf と同じ中身の `format` を足すと新しい dxf になり、2 回目からはそれを使い回す。dxf の数は `unzip -p <ブック> xl/styles.xml | grep -o '<dxfs count="[0-9]*"'` で見る

## 片付け

```sh
kill <起動したときに控えた PID>                       # 名前やポートで止めない
playwright-cli -s=<自分のセッション> close
```

スクリーンショットとログは消さない（能力の確かめのブックの画像だけは見た後に消す）。置いた場所を報告に書く。
