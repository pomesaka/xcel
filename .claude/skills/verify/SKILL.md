---
name: verify
description: xcel の画面（cmd/xcel-serve と web/）を起動し、ブラウザで開いて確かめる手順。セルと行と列の挿入と削除は、実際のブックの複製を開いたサーバーに HTTP と CLI から当てて確かめる節もある。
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
- スクリプトの中でフォルダを変えて起動するときは `(cd <dir> && exec env XCEL_PORT=<port> <xcel-serve> <book>) &` と `exec` を付ける。付けないと `$!` がサブシェルの PID になり、それを kill してもサーバーが残って、次に起動したサーバーのポートを奪う。起動の後に `lsof -t -nP -iTCP:<port> -sTCP:LISTEN` が `$!` と同じかを見る
- 1 行目に `http://127.0.0.1:<port>/#k=<トークン>` が出る。トークンは `~/.cache/xcel/token` にある。会話、ファイル、ログに書き写さない。2 行目は `open_ms`（読み込み）と `recalc_ms`（開いたときの再計算）
- `XCEL_TODAY=yyyy-mm-dd` で TODAY() の日を決める。無ければ手元の日付
- `--demo` の大きさは `XCEL_DEMO_ROWS`、`XCEL_DEMO_COLS`。`XCEL_DEMO_DENSE=1` で全部のセルに文字を入れる（いちばん重い場合。このときガントの塗りは条件付き書式でなくセルの書式）
- 能力の確かめのブックは `XCEL_CAPABILITY_XLSX` のパスで開く。取引先の資料なので、スクリーンショットはスクラッチの場所に置き、見た後に消す。値、シート名、人の名前を報告やコミットに写さない
- サーバーは起動したときに 1 回だけ、起動したフォルダからの相対パス `_build/js/release/build/web/web.js`（`XCEL_WEB_JS` で変えられる）を読み、その中身を `GET /app.js` で返し続ける。js をビルドし直したら、サーバーを起動し直してから `reload` する。リポジトリの直下で起動する。ブックのフォルダ（スクラッチの work など）で起動するときは、`XCEL_WEB_JS=<写した先>/_build/js/release/build/web/web.js` を付ける
- CLI（`xcel`）は、同じビルドの `cmd/xcel-serve/xcel-serve.exe` の中身と、つないだサーバーの `GET /api/book` の `build` が違えば、書き込みを断る。`moon run cmd/xcel` だけを打つと xcel-serve.exe が作り直されないので、CLI と xcel-serve は同じ `moon build --target native --release` で作り、その xcel-serve.exe で起動する
- 同じ作業コピーで別のセッションが `moon build` すると、次に起動するバイナリと `app.js` が入れ替わる。版を止めて確かめるときは、作業コピーをスクラッチへ写してそこでビルドし、そのフォルダで起動する

```sh
jj log -r @ --no-graph -T 'commit_id.short()'      # 写す版を控える
rsync -a --delete --exclude _build --exclude .jj --exclude .git ./ <スクラッチ>/snap/
cd <スクラッチ>/snap && moon build --target js --release && moon build --target native --release
```

確かめる版が作業コピーの @ でなく親（@-）で、@ が main とのマージのときは、rsync でなく `git --git-dir=<リポジトリ>/.git archive <commit> | tar -x -C <スクラッチ>/snap` で、その版の木だけを写す（rsync は main を混ぜた木を写す）。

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

- API: トークン無しは 401、Host か Origin が違えば 403。`GET /api/book`（ファイル名とシート）、`GET /api/sheet?name=S`（形。無いシートは 404）、`GET /api/cells?name=S&r=0&c=0`（塊。負の番号は 400）、`GET /api/table` の口は無い（404）。`xcel table` は、そのブックを開いた `xcel-serve` があれば `POST /api/read` で聞く
- 書き込みと SSE: `curl -N "http://127.0.0.1:<port>/api/events?k=<トークン>"` をつないだまま、`curl -X POST -H "x-xcel-token: <トークン>" -H 'content-type: application/json' --data-binary '{"sheet":"WBS","cells":[{"at":"B3","value":"abc"}]}' http://127.0.0.1:<port>/api/set` を送ると、返事と同じ JSON の `event: change` が届き、`version` が 1 増える。本文の形と断る場合は `docs/agent-guide.md` の「書く」と `cmd/xcel-serve/edit.mbt` の `parse_set_request` にある。式は `"value"` でなく `{"at":"G1","formula":"TEXT(1234.5,\"#,##0.00\")"}`（先頭の `=` を付けない）で送る。`"value":"=…"` は文字として書かれる（形は `src/view/entry.mbt` の `entry_of_json`）。開いている画面は、どのシートの change でも今のシートの見える塊を取り直す（条件付き書式は別のシートのセルを読むことがある）。SSE をつなぎ直したときも取り直す
- CLI の書き込み: ファイルから開いたサーバー（`--demo` は断る）に、`XCEL_PORT=<port> ./_build/native/release/build/cmd/xcel/xcel.exe set <同じブック> A1 =1+2`。開いている画面のセルが変わる。別のブックのパスか、サーバーを止めてから打つと、終了コード 1 と `{"error"}`。`set <同じブック> --cells '{"A300":"1","B300":"=A300*2","C300":"x"}'`（と `echo '<同じ JSON>' | … set <同じブック> --cells -`）で、`GET /api/agent-changes` の 3 セルが同じ `version` を持ち、画面のエージェントの変更の一覧が 1 行（`S!A300:C300`、「3 セル」）
- 保存: テスト用のブックは python3 の `zipfile` で最小の xlsx（`[Content_Types].xml`、`_rels/.rels`、`xl/workbook.xml`（`<calcPr calcId="191029"/>` 付き）、`xl/_rels/workbook.xml.rels`、`xl/worksheets/sheet1.xml`）を組み、複製を `<名前>.orig.xlsx` に残す。計算できない式（`<f>NOSUCHFN(A1)</f><v>7</v>`）を持つブックと持たないブックを作る。ブックを相対パスで `xcel-serve` に開き、`XCEL_PORT=<port> xcel set <ブック> A1 5` の後に `XCEL_PORT=<port> xcel save <ブック>` を打つ
  - 終了コード 0、`{"saved": 絶対パス, "version", "full_calc_on_load"}`。同じフォルダに `<ブック>.xcel-saving` が残らない
  - `xcel diff <複製> <ブック>` に、書いたセルと下流の式のセルだけが出る。何も書かずに save したファイルは `cmp` で複製と同じ。ただし揮発性の関数（`OFFSET`、`INDIRECT`、`NOW` など）を使う式とその下流は、開いたときに計算し直すので、保存された値が計算と違うブックでは `<v>` が変わる（`xcel diff` は両方を計算し直して読むので何も出ない）
  - `full_calc_on_load` は、計算できない式を持つブック（開いたときか、`set` でそういう式を書いたとき）で true、無ければ false。`unzip -p <ブック> xl/workbook.xml | grep -o '<calcPr[^>]*>'` で `fullCalcOnLoad="1"` の有無を見る。一度 true になったら、式を直しても下りない
  - 続けてもう 1 回 save すると `cmp` で同じバイト列。`xcel changes` の中身と `GET /api/book` の `version` は save の前後で変わらない
  - サーバーを止めて同じブックで開き直すと、書いた値が `GET /api/cells` と `xcel read` に出る
  - `--demo` に `POST /api/save` は 409 と `{"error"}`。`xcel save` は、サーバーへ送る前に「ファイルを開いていない」で終了コード 1。書けないフォルダ（`chmod a-w`）では 500 と `{"error"}`（権限が無いことと直し方。OS の言い方は `detail`）で、一時ファイルは残らない。ファイルだけを `chmod 444` にすると、フォルダが書けても 409 と「<絶対パス> は読み取り専用。…（chmod u+w）から、もう一度保存する」で断り、ファイルの中身（`cmp`）、mode、`saved_version` は変わらない（フォルダも 555 なら、こちらの 409 が先に出る）。保存はファイルの mode を保つ（`chmod 640` の後の保存で `stat -f '%Lp' <ブック>` が 640 のまま）。画面の ⌘S と保存のボタンは、`--demo` では送った後に `#status` に断りを出す（保存の確かめはファイルから開いたサーバーで）
  - 画面の保存のボタン（`#save`）: 状態は `.label` の文字、`aria-disabled`、class `unsaved`、`document.title` の頭の「● 」で見る。`GET /api/book` と `xcel changes` の `saved_version` が `version` と同じなら「保存済み」。`event: saved` は `saved_version` が変わった保存でだけ流れ、同じ版をもう一度保存しても流れない。断られると（書けないフォルダは 500、読み取り専用のファイルは 409）、`#status` に「保存できなかった: <返事の error>」が出て（状態の番号は出ない）印が残る。ボタンは `page.getByRole("button", { name: /^保存/ })` で引く（名前は「保存（保存していない変更がある）」のように状態の説明が付く）。画面の「+」で足したシートは保存できるので、保存の断りはこの 500 で作る。起動し直した後の見誤りは、書いて保存してから xcel-serve を起動し直し、つなぎ直した画面で見えている行に書いて「保存」になるかを見る（見えていない行を押すと書けず、版が 0 のまま）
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
  - 文字の色と下線（`--color`、`--underline`）: `styled.xlsx` は下線のフォントを持たないので、二重下線（`<u val="double"/>`）のフォントを持つ xlsx を python3 の `zipfile` で組む。線が文字の幅に合うかは、`#grid` の `getImageData` で行の帯を読み、`min(R,G,B) < 170` の画素（白と格子の線を除く）が横に 6px 以上続く行のうち、帯の一番下の長い行を下線、その上の行の画素の左右の端を文字の幅として比べる（headless では `canvas.width` と CSS の幅が同じ）。同じ高さに別の列の下線があると取り違えるので、読む横の範囲は 1 つの列（はみ出す文字は空の列まで）に絞る。画面は二重線も一本線で描く。`xcel check` の既定の規則に `low-contrast` は入らないので、`--rule low-contrast` か `--profile report` を付ける
  - 書式の保存: `xcel save` の後に `python3 -I .claude/skills/verify/styles_check.py styled.orig.xlsx styled.xlsx` で、元の fonts、fills、cellXfs などが先頭にそのまま残り count が合うか（最後の行が `STYLES_OK`）を見る。件数と真偽だけを出すので、能力の確かめのブックにも使える。`XCEL_PORT` を付けない `xcel read` はファイルを読むので、保存の後に表示の文字が変わる。何も変えずに（同じ書式を当て直しただけでも）保存したファイルは `cmp` で元と同じ
  - 書式の誤り: `--fill red`、範囲 `ZZZ`、`--bold --no-bold`、項目なしは、終了コード 1、標準出力は空、標準エラーに `{"error"}`
- 書式の帯（画面）: `styled.xlsx` を開き `resize 1280 800`。`make_comment_book.py` の `cb.xlsx` と `merge.xlsx` は `styles.xml` を持たないので、`GET /api/book` の `can_format` が false で、書式のボタン（結合と解除を除く）は `aria-disabled="true"`、`title` が「このブックは styles.xml を持たないので、書式を変えられない」になり、押せない。⌘B は `/api/format` を送らず `#status` に同じ理由を出す。結合と解除、390 幅の `#fmt-toggle` は押せる。書式の確かめには使えない。見出しは `/api/set` で A13:F13 に文字を書いて作る。列の中心の x は A 90、B 180、C 268、D 357、E 446、F 535、行 r の y は 112 + (r-1)*20（390 の幅で「書式」を開くと帯が 2 行に折り返し、`#scroller` の top が 124 から 192 に下がって、y は 224 + (r-1)*20）
  - 判定は帯の `aria-pressed`、`#fmt-fill` の `aria-label`、`GET /api/cell?sheet=S&at=<番地>` の `format`（`{"bold","fill","align"}`。条件付き書式は入らない）で見る。塊の flags は標準の数でも右（4）を持つので、揃えを決めたかは `format.align` で見る
  - 帯のボタンは `run-code` の `page.click('#fmt-bold')` で押す。`playwright-cli click` は snapshot の ref を取り、CSS のセレクタは効かない。押した後も `document.activeElement.id` が `editor` のままか見る。`aria-disabled="true"` のボタンは playwright が「not enabled」で 5 秒待って失敗するので、押せないボタンを押して何も送らないことを見るときは `page.click('#fmt-unmerge', { force: true })` で押す
  - 元に戻すとやり直す（`#fmt-undo`、`#fmt-redo`）: 押せるかは `aria-disabled`。押すと ⌘Z、⌘⇧Z と同じ本文の `/api/set` か `/api/format` が 1 回。`cb.xlsx` でも押せる。描き直しで属性を書かないことは、`MutationObserver` を 2 つと `#fmt-filter` に張り、矢印、PageDown、wheel の後に数えて 0 を見る
  - 罫線（`#fmt-border`、`#fmt-border-menu`）: 項目は `page.getByRole("menuitem", { name: "格子" })` で押す。`/api/format` に `{"range","border":"all","line":"thin"}`（太い外枠は `outside` と `medium`）。線は `GET /api/cells?name=S&r=0&c=0` の 7 つ目と `borders` で見る（選んだ枠が線に重なり、screenshot では見分けにくい）。キーは `page.focus("#fmt-border")` の後に Enter か ↓ で開き、Esc で閉じて focus がボタンに戻る
  - 表示の形式と小数の桁: `xcel set styled.xlsx M2 1234.5`（M は 1280 で x が `#scroller` の left + 46 + 12*89 + 32）。M2 で `[data-decimals=up]` を押すと `GET /api/range?name=S&range=M2` の `text` が `1234.50`、もう一度で `1234.500`、`[data-decimals=down]` で 1 桁ずつ減り、⌘Z 1 回で 1 歩戻る。`#fmt-num` の `textContent` は打つ先の形式がメニューの項目と同じならその名前（「標準」「通貨」）、違えば「形式」。メニューは `page.getByRole("menuitemradio", { name: /通貨/ })` で押し、今の形式の項目だけ `aria-checked="true"`。日付のセルで増やすを押すと `GET /api/book` の `version` が変わらない。390 で「書式」を開いても `.fmt-pair` の 2 つは同じ行に並ぶ
  - 390 と明暗: `page.emulateMedia({ colorScheme: "dark" })` で `data-theme` が `luma-dark` になる（格子の canvas は明るいまま）。溢れは `document.documentElement.scrollWidth` が `innerWidth` と同じか、メニューの `getBoundingClientRect()` が窓の中かで見る
  - ほかから変える: `XCEL_PORT=<port> xcel format styled.xlsx C3 --fill '#123456'` を、画面で帯を押した後と Cmd+Z の前の間に打つ。2 つめのタブは `run-code` の中で `page.context().newPage()` を作り `page.url()` へ `goto` すると、トークンを打たずに開ける。`run-code` の中では `URLSearchParams` も定義されていないので、トークンは `page.url().match(/k=([^&]+)/)[1]` で取る
  - 65536 セルを超える範囲は `styled.xlsx` の格子（224 行 × 37 列ほど）では作れない。`--demo` を別のポートと別のセッション（`-s=demo`）で開き、A 列を押してから `scroller.scrollTop = 12000; scrollLeft = 6000` の後に Shift を押しながら右下を押す（A302:GZ633 ほど）。範囲の内で当てると全部のセルに付くので、Cmd+Z で戻す
  - 条件付き書式の塗り: `--demo` を開いた直後の N2（x 812、y 152）は条件付き書式で青いが、`#fmt-fill` は「塗りなし」
  - シートを開く前の「書式」: `route '**/api/sheet*' --status 500 --body '{"error":"x"}'` の後に `reload` すると、シートを開けないまま帯が残る。終わったら `unroute`
- 行と列の挿入と削除: `python3 -I .claude/skills/verify/make_cols_book.py <スクラッチ>/work` で `cols.xlsx`（S1 に値と式と `<cols>` の幅、S2 に S1 を指す式と `SUM(S1!B:B)`、Edge の XFD1 に値）と `cols.orig.xlsx` を作り、`xcel-serve` で開く。`xcel insert-cols <ブック> --sheet S1 C 2`、`xcel delete-cols <ブック> --sheet S1 B`、`xcel insert-rows <ブック> --sheet S1 1` を打ち、返事の `edit.axis`、`/api/events` の `event: rows` を見る
  - `xcel read` は、そのブックを開いた `xcel-serve` があればサーバーの今の値で答える（`"source": "server"`）。サーバーのポートが既定と違うときは `XCEL_PORT` を付ける。付けないとファイルを読み、`save` するまで編集の前の中身を返す。`xcel dump` はいつもファイルを直に読む。編集の後の値は `GET /api/cells?name=S&r=0&c=0` でも見られ、式と `<cols>` は `xcel save` の後に `xcel dump <ブック>` と `unzip -p <ブック> xl/worksheets/sheet1.xml` で見る
  - 断る例: `insert-cols <ブック> 3`（列の文字でない）と `XFE` は使い方の誤りで終了コード 1。小文字の `c` は C 列として通る。`insert-cols <ブック> --sheet Edge A` は XFD1 を押し出すので終了コード 1 で、`GET /api/book` の `version` が上がらない
- こぼれる式: `xcel set <ブック> B1 '=SEQUENCE(3)'` の後に `GET /api/cell?name=S&at=B2` で、こぼれた値を見る。ファイルを読む `xcel read` は、xcel の保存が `cm` を書かないので、保存した後の read は `"spill"` でなく `"array"` を出す。`"spill"` を見るには、`<c r="B1" cm="1"><f t="array" ref="B1:B3">` を持つブックを python3 の zipfile で作って read する
- こぼれる式の画面: こぼれた範囲のセルに打つと持ち主が `#SPILL!` になり、Cmd+Z でこぼし直す（空に戻る）。返事の `written[].before` は、こぼれた値でなく `{"value":null}`
- 行の高さと列の幅: `cols.xlsx` を開き、`/api/events` を聞きながら `XCEL_PORT=<port> xcel col-width cols.xlsx --sheet S1 B:C 15`（元の `<col>`）、`F 8.5`（情報の無い列）、`A default`、`xcel row-height cols.xlsx --sheet S1 1 25`、`10 40`（行の無い所）、`3:5 18`、`1:2 default` を打つ。返事の `before`（`null` は既定）と同じ JSON の `event: size` が届き、`GET /api/sheet?name=S1` の `col_widths`、`row_heights` が変わる。同じ大きさをもう 1 回送ると `version` は上がらず、event も来ない HTTP の `POST /api/cols/width` の `at` は 0 から数えた列の整数で書く（`"B"` のような綴りは 400）
  - 属性が残るか: `python3 -I .claude/skills/verify/make_size_book.py <スクラッチ>/work` の `size.xlsx`（`<col>` に style、hidden、outlineLevel、`<row>` に spans、s、customFormat、hidden）で、大きさを変えて `xcel save` し、`unzip -p size.xlsx xl/worksheets/sheet1.xml | rg -o '<cols>.*</cols>|<row [^>]*>'` を `size.orig.xlsx` と比べる。変わるのは `<col>` の min、max、width と `<row>` の ht、customHeight だけ。元の大きさか default に戻して保存すると `<row>` は元の文字に戻る（`<cols>` は分かれたまま `min="2" max="2"` などで残る）。何も変えずに save したファイルは `cmp` で元と同じ
  - 挿入と削除と混ぜる: `insert-cols`、`col-width`、`delete-cols`、`row-height`、`insert-rows` を混ぜて打ち、save の前と、xcel-serve を起動し直した後の `GET /api/sheet` を `jq -c 'del(.chunk)'` で比べる。挿入した列は左の列の幅を写す
  - 誤り: `row-height <ブック> 0 10`、`3 1e3`、`col-width <ブック> 3 10`、`D:B 10`、幅 256、高さ 410、0 は、終了コード 1、標準出力は空、標準エラーに `{"error"}`。255 と 409 は通る
  - 能力の確かめのブックでは、複製を `--sheet` 無しで（最初のシートに）変えて save し、`python3 -I .claude/skills/verify/size_check.py <元> <保存した> 2,3`（変えた行の番号）で見る。件数と真偽だけを出す。`other_parts_differ 0`、`first_sheet_same_except_cols_and_rows True`、変えた行の `changed_attrs` が ht と customHeight だけなら通り。続けて `xcel resave <保存した> <スクラッチ>/out.xlsx` の `same` が true
  - 画面の見出しの境: `size.xlsx`（A 10、B:D 20、F 非表示、行 1 が 20pt、行 3 非表示、行 4 が 30pt）を開き `resize 1280 800`。境の座標は `/api/sheet` から求める。列の px は `floor(幅 * 7 + 5)`（既定の幅は 8.43 で 64px）、行の px は `round(ポイント * 4 / 3)`（既定 15pt で 20px）、非表示は 0。列 i の右端の x は `#scroller` の left + 46 + （A から i までの px の和）、見出しの y は top + 10。行 i の下端の y は top + 22 + （1 行目から i までの px の和）、見出しの x は left + 20。size.xlsx では A|B 75、B|C 220、E と非表示の F の境 574、行 2 の下端 47（行 3 が非表示）。カーソルは `document.getElementById("scroller").style.cursor`（境の ±4px で `col-resize` か `row-resize`、ほかは空）
  - 押して動かす: `run-code` の `page.mouse.move`、`down`、`move` を 2 回、`up`。送った本文は「コメントのパネル」の fetch を包む init script を張って `window.__posts` で読む（init script は `run-code` のたびに足されるので、`if (window.__wrapped) return; window.__wrapped = true;` で 1 回だけ包む。包みが 2 重だと POST が 2 回ずつ記録される）。`{"sheet","at","count":1,"width"|"height","base"}` が 1 回、動かさずに離すと 0 回。非表示の F の隣の境は `at` が 4（E）、行 2 の下端は `at` が 1。左へ大きく引くと幅 1（12px）で止まる。窓の右端（x 1279）で離しても送る
  - ダブルクリック: `page.mouse.dblclick`。列は画面で測った文字の幅で送り、行は中身の高さ（下の「行を中身に合わせる」）。列を丸ごと選んだ中の境なら、選んだ全部を `"widths"` の並び 1 つで送る。列の見出しの右クリックの `#line-menu [data-act=fit]`（「幅を中身に合わせる」）も同じ。非表示の行の文字は測らない（`xcel set size.xlsx A3 <長い文字>` の後に A の境で幅 2.43 ほど）。文字の無い列（G）は送らない。結合の中の文字も測らない（`merge.xlsx` の B8 に長い文字を書いて B の境で、B5 の 3 だけの幅 1.14 ほど）。見えていない塊の文字も測る（`xcel set size.xlsx --sheet S1 C5000 <長い文字>` の後に C の境で幅 67 ほど）。塊が取れないときは、`page.route(/\/api\/cells\?.*&r=([3-9]|\d\d)&/, …500…)` を張ってから `reload` し、C の境をダブルクリックすると送らず `#status` に「列の文字を読めなかったので、幅を合わせなかった」。`unroute` の後にもう 1 回で送る。`#status` が 2 行になると帯が伸び、格子が 12px ほど下へずれるので、境の座標は操作の前に `#scroller` の位置から測り直す
  - 断られる: `page.route('**/api/cols/width', r => r.fulfill({status: 409, …}))` でドラッグすると、離した後に元の幅へ戻り（元の境の上でカーソルが `col-resize`）、`#status` に「列の幅を変えられなかった（409）: <error>」。次に通ると消える
  - 編集の中身待ち: init script に `if (window.__delay && String(u).includes(window.__delay)) return new Promise(r => setTimeout(r, 3000)).then(() => f(u, o));` を足し、`window.__delay = "/api/cell?"` の後にセルを押して F2、すぐに境をダブルクリックすると、何も送らない
  - 固定: `fz.xlsx`（1 行 1 列を固定）で `scrollLeft = 100; scrollTop = 50` にすると、固定の A の中（left + 46 + 28、スクロールした B の右端が重なる）は掴まず、left + 46 + 156 は D（`at` 3）、left + 46 + 64 は固定の A（`at` 0）、行は top + 22 + 30 が 4 行目（`at` 3）
  - ほかからの変更: 画面で `performance.getEntriesByType("resource")` の `/api/sheet?` の数を数え、`xcel col-width size.xlsx --sheet S1 G 30` の後に 1 増え、`--sheet S2`（開いていないシート）では増えない。`xcel merge` も同じ
- 結合と解除: `python3 -I .claude/skills/verify/make_merge_book.py <スクラッチ>/work` で `merge.xlsx` と `merge.orig.xlsx` を作る（S は `<mergeCells>` に B8:C9、E8:F8 を持ち、C9 に値。N は `<mergeCells>` を持たず、sheetData の後ろに autoFilter、dataValidations、pageMargins）。`/api/events` を聞きながら `XCEL_PORT=<port> xcel merge merge.xlsx --sheet S G2:H4`（空）、`--sheet S D2:E3`（左上の D2 だけに値）、`xcel unmerge merge.xlsx --sheet S B8:F9`（2 つ外れる）、`--sheet N A2:B3` を打つ。返事と同じ JSON に `"op"` を足した `event: merge` が届き、`GET /api/sheet?name=S` の `merges`（`[上の行, 左の列, 下の行, 右の列]`、0 から数える）が変わる。外れるものが無い unmerge は `version` が上がらず、event も来ない
  - 断る例: `--sheet N A1:B1`（B1 に値）、`--sheet S A5:B6`（B5 に式）、`D3:D4`（結合と重なる。`blocking` は無い）、`G1`（1 セル）、`xcel set merge.xlsx --sheet S J1 '=SEQUENCE(3)'` の後の `J2:K2`。終了コード 1、標準エラーに `{"error", "blocking"}`、`version` は上がらない。CLI の誤り（範囲の抜け、`B2:`、引数の余り）も終了コード 1 と `{"error"}`
  - 結合の中へ書く: 結合の左上でないセル（S の C9 など）への `xcel set` は `skipped` の `why` が `merged`（`merge` に結合）で終了コード 1。左上と結合の外は書け、`''` で空にするのは受ける
  - 保存: `xcel save` の後に `python3 -I .claude/skills/verify/merge_parts.py merge.orig.xlsx merge.xlsx`。変えたシートが `same_except_mergeCells True`、`order_ok True`（`<mergeCells>` が CT_Worksheet の順の位置）、ほかの部品は `non_sheet_parts_differ 0`。件数と真偽だけを出すので、能力の確かめのブックにも使える。`xcel read` の `merged` は保存の後に変わる。結合を足して外しただけで保存すると `cmp` で元と同じ（既にある結合を外して足し直すと、`<mergeCell>` の並びが変わる）。行と列の挿入と削除を混ぜたときは `same_except_mergeCells` が False になるので、save の前と起動し直した後の `merges` を比べる
  - 画面の「結合」「解除」: `merge.xlsx` を開き `resize 1280 800`。列はどれも 64px、行は 20px なので、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10。`#fmt-merge` と `#fmt-unmerge` の `aria-disabled` を見る。A1 は両方 true、B8（結合 B8:C9）は結合 true と解除 false、G2 から Shift で H3 は結合 false と解除 true。押すと `/api/merge` に `{"sheet","range":"G2:H3","base"}` が 1 回、`event: merge` で `/api/sheet` を取り直して解除が押せるようになる。C9 から Shift で D10 は `#addr` が B8:D10 に広がり、解除で B8:D10 を送る。断られる例は N のタブ（`page.getByRole("tab", {name: "N"})`）の A1:B1 で、`#status` に「結合できなかった（409）: …（B1）」
- 行と列の削除の元に戻す: 削除の返事の `undo` を curl でそのまま `/api/rows/insert`（列は `/api/cols/insert`）へ送る。戻ったかは `/api/cell` の `input` と `validation`、`/api/sheet` の `merges` と `row_heights`、`/api/comments` を削除の前と比べる。`/api/sheet` には outline（`outlineLevel`、`collapsed`）が出ないので、戻した後に必ず `POST /api/save` まで打ち、開き直した `/api/sheet` と塊を削除の前と比べる。上か左の行か列に `outlineLevel` のあるブック（`<col min="2" max="2" hidden="1" outlineLevel="1"/>` の B と、`<col>` の無い C で C を消す）は、保存で初めて断られたことがある
- 表、メモ、図のあるシート: `python3 -I .claude/skills/verify/make_placed_book.py <スクラッチ>/work` で `placed.xlsx` と `placed.orig.xlsx` を作る（P の表 T1 が A2:B6 で B は計算列 `A*2`、メモが D4 と D10、図は E2:G5 の twoCellAnchor と A12 の oneCellAnchor）。編集ごとに作り直したブックで `xcel-serve` を起動し、`insert-rows`、`delete-rows`、`insert-cols`、`delete-cols`、`move`、`sort` の後に `xcel save` して、`unzip -p placed.xlsx xl/tables/table1.xml`（`ref`、`autoFilter`、`calculatedColumnFormula`）、`xl/comments1.xml`（`<comment ref>`）、`xl/drawings/vmlDrawing1.vml`（`x:Row`、`x:Column`、`x:Anchor`）、`xl/drawings/drawing1.xml`（`xdr:from`、`xdr:to` の `xdr:row`、`xdr:col`）を見る。断る例（表の見出しの行の削除、`delete-rows 3 4`、`insert-cols B`、`delete-cols E 3`、表、メモ、図に掛かる元か先の `move` と `sort`）は終了コード 1 で `GET /api/book` の `version` が上がらない。消えたメモは返事の `comments_removed`（xcel のコメントの id）に出ないので、comments1.xml で見る。保存の後は `python3 -I scripts/xlsx-validate.py --baseline placed.orig.xlsx placed.xlsx`
- 範囲の移動: `python3 -I .claude/skills/verify/make_move_book.py <スクラッチ>/work` で `move.xlsx` と `move.orig.xlsx` を作る（S、T、H の 3 枚。式、名前の定義 Tot と Rng、結合 E1:F2、太字の A4、H!A1 のハイパーリンク）。`XCEL_PORT=<port> xcel move move.xlsx --sheet S A1:A4 J1`、`--sheet S --to-sheet T B1:C1 D1`、`--sheet S K10 G1`（H1 が `#REF!`）を打つ。返事の `undo` を curl で `POST /api/move` へ送ると元に戻り、その返事の `undo` でやり直せる。保存の前の中身は、ブックを開いているサーバーの `XCEL_PORT` を付けた `xcel read`（`"source": "server"`）か `GET /api/cell?name=S&at=B1` の `input` で見る。保存して起動し直した後の名前の定義は `unzip -p move.xlsx xl/workbook.xml` で見る。断る例は `E1:E2 Z1`（結合）、H の `A1 C1`（ハイパーリンク）、`J2:K2 XFD1`（400）で、どれも `version` は上がらない。元と同じ所への移動（`J2:J5 J2`）も `version` は上がらない
  - 元に戻すで結合、規則、名前、配列数式が戻るか: `python3 -I .claude/skills/verify/make_undo_move_book.py <スクラッチ>/work` で `undo.xlsx` と `undo.orig.xlsx` を作る（S の結合 D1:E2、配列数式 G1:G2、条件付き書式 I1:I3、入力規則 J1:J3、動かす元 K1:L3 と K5。名前 Tot、Rng、Tn）。`POST /api/move` で `K1:L3→D1`（結合）、`K1:K2→G1`（配列数式）、`K5→A3`（Tot が `#REF!`）、`A1→M1`（Rng と式の範囲の端だけ動く）、`K1:L1→I2`（規則の一部）を送り、返事の `undo`（`moved` 付き）を送り返す。`restored.skipped` が `[]` で、`POST /api/save` の後に `xcel read`、`xcel validations`、`xcel cf --rules`、`unzip -p undo.xlsx xl/workbook.xml` の名前が `undo.orig.xlsx` と同じになる。同じ `undo` の 2 回目と、起動し直した後の `undo` は 409。移動の後に `POST /api/merge`、`POST /api/cf`、式のセルへの `POST /api/set` をしてから戻すと、`skipped` に `{"sheet":"S","part":"merges"}`、`{"sheet":"S","part":"conditional_formats"}`、`{"sheet":"S","at":"B1"}` が入る。移動の後に行と列の挿入か削除、ほかの移動、並べ替え、シートの追加か名前の変更（ほかのシートでも）をすると、移動の undo は 409 で版も変わらない。後の移動を先に戻せば、前の移動の undo は通る
- 並べ替え: `python3 -I .claude/skills/verify/make_sort_book.py <スクラッチ>/work` で `sort.xlsx` と `sort.orig.xlsx` を作る（S の A1:E9。1 行目は見出し、A は id の 1..8、B は数、文字、TRUE/FALSE、空の混ざった鍵、C は `=A{r}*10`、D は 1 つ上の `=A{r-1}`、E は x と y。範囲の外の G1 `=B3`、G2 `=A2`、G3 `=SUM(A2:A9)`。M は結合 A2:B2）。`XCEL_PORT=<port> xcel sort sort.xlsx --sheet S A1:E9 --key B --header` で A2:A9 の id が 5,1,8,2,6,7,3,4、`--key B:desc` で 3,7,6,2,1,8,5,4（空の id 4 は降順でも最後）、`--key E,B:desc` で 3,7,2,8,5,6,1,4。並びは `GET /api/cells?name=S&r=0&c=0` の A 列、式は `GET /api/cell?name=S&at=C2` の `input` で見る。返事の `undo` を curl で `POST /api/sort` へ送ると元に戻り、その返事の `undo` でやり直せる。`xcel hide-rows sort.xlsx --sheet S 5` の後の `--key B` は 5,1,8,4,2,6,7,3（id 4 の行が動かない）。断る例は `--sheet M A1:B4 --key A`（結合、409）と `--sheet S A1:E9 --key G`（範囲の外、400）で、どちらも終了コード 1 と `{"error"}`。保存の後は `xcel read sort.xlsx --sheet S --range A1:G9` と `python3 -I scripts/xlsx-validate.py --baseline sort.orig.xlsx sort.xlsx` で見る
- シートの足し、名前の変更、削除: `python3 -I .claude/skills/verify/make_sheets_book.py <スクラッチ>/work` で `sheets.xlsx` と `sheets.orig.xlsx` を作る（Data、`空白 入り`、Calc。Calc はほかの 2 枚を指す式、全体とシートだけの名前の定義、条件付き書式と入力規則の式、ハイパーリンクの location を持ち、workbook.xml は `bookViews` の `activeTab="2"` を持つ）。`/api/events` を聞きながら `XCEL_PORT=<port> xcel add-sheet sheets.xlsx New`、`xcel rename-sheet sheets.xlsx '空白 入り' 'Sp 2'`、`xcel delete-sheet sheets.xlsx Data` を打つ。返事と同じ JSON の `event: sheets` が届き、`GET /api/book` の `sheets` が変わる
  - 値と式は `GET /api/cells?name=<シート>&r=0&c=0`（表示の文字）と `GET /api/cell?name=<シート>&at=A1`（`input`）で見る。`/api/cell` のシートの引数は `name`（`sheet=` は無視され、1 枚目のシートを返す）。名前の変更では `input` のシートの名前だけが変わり、表示の文字は変わらない。削除では指していた式が `#REF!` になり、変わったセルの数が返事の `changed` に合う（名前の定義 `SpB` を通して読む Calc の A9 も入る）
  - 保存: `xcel save` の後に `unzip -p sheets.xlsx xl/workbook.xml` で `<sheets>`、`definedNames` の `localSheetId`（消したシートより後ろは 1 つ詰まり、消したシートだけの名前は消える）、`activeTab` を見て、`xl/_rels/workbook.xml.rels` と `'\[Content_Types\].xml'`（unzip には `[` を逃がして渡す）、`unzip -l` で部品の足し外しを見る。xcel-serve を起動し直して `GET /api/book` と値が保存の前と同じ。何も変えない保存は `cmp` で元と同じ
  - 名前を変えて行を足すなどを混ぜたときは、save の前と起動し直した後の `/api/cell` と `/api/cells` を比べ、`xcel read` で式を見る
  - 断る例: 名前の決まり違反（`a/b`、32 文字、`'abc`、大文字小文字を問わない `History` など）、同じ名前（大文字小文字を区別しない）、無いシート、最後の見えるシート（Data を隠したブックで、見える 2 枚を消す）、`POST /api/comments` でコメントを付けたシート。終了コード 1、標準エラーに `{"error"}`、`version` は上がらない
  - 画面のタブ: `sheets.xlsx` を開き `resize 1280 800`。タブは `#tabs > [role=tab]`（`aria-selected` が今のシート。`run-code` で `page.locator("#tabs > [role=tab]", { hasText: /^Calc$/ })` で引く）、「+」は `#sheet-add`、メニューは `#tab-menu`（`[data-act=rename]`、`[data-act=left]`、`[data-act=right]`、`[data-act=delete]`）、確認は `#sheet-dialog`（`button[value=delete]` と既定の focus の「やめる」）、名前の欄は `#tabs > input.tab-rename`。送った本文は「コメントのパネル」の fetch を包む init script（`window.__wrapped` で 1 回だけ包む）の `window.__posts` で読み、focus は `document.activeElement` の id か class で見る
  - 「+」: 2 回押すと `/api/sheets/add` に `Sheet4`、`Sheet5` が送られ、末尾に足したタブが選ばれる。`POST /api/sheets/rename {"sheet":"Data","name":"SHEET6"}` の後の「+」は `Sheet7`（大文字小文字を問わず避ける）
  - 名前の変更: タブの `dblclick()`（mousedown の 2 回目で決める）か、タブに focus して F2 で欄になる。`Meta+a` の後に打って Enter。今のシートを変えても `#addr` と `scrollTop`、`scrollLeft` は残る。`renamed`（Renamed がある）は 409、`a/b` と空は 400 で、`#status` に理由、欄は打った文字のまま開き直す。Esc は元の名前に戻し、タブへ focus。欄の外（格子）を押すと送り、断られたら欄を開き直さず元の名前に戻る。欄を開いたまま `POST /api/sheets/add` を送っても、欄と打った文字は残る
  - メニュー: 右クリック（`click({ button: "right" })`）か、タブに focus して Shift+F10。Shift+F10 は「名前を変える」に focus が入り、ArrowDown で「削除」、もう一度で戻る。Esc はどちらで開いても閉じる。メニューの外を押しても閉じる。「削除」で `#sheet-dialog` が開き、Enter（やめる）でタブへ focus が戻る。消すと格子（`editor`）へ。今のシート（2 番目）を消すと、同じ位置のシートが開き、`#s=` も変わる。見えるシートを 1 枚まで消してから最後を消すと 409 と `#status`。`make_comment_book.py` の `cb.xlsx` で Two を消すと「コメントのあるシート Two の名前の変更と削除は、まだできない」
  - ほかからの変更: Data の C3 を選んで `scrollTop = 40` にし、`xcel add-sheet`、`xcel rename-sheet sheets.xlsx Calc Calc2`、curl の `/api/sheets/delete` を打つと、タブが変わり、`#addr`、`scrollTop`、`/api/sheet?name=Data` の取得の数は変わらない。開く途中のシートは、init script に `window.__delay`（`/api/sheet?name=Calc`）で 3 秒遅らせる口を足し、Calc を押してすぐ今のシートを消すと、Calc が開く。xcel-serve を起動し直すと、つなぎ直した後にタブがファイルの並びに戻る
  - 元に戻す: 画面で Data の C3 に打った後に `xcel rename-sheet sheets.xlsx Data Data9` を打ち、Cmd+Z で `/api/set` が `Data9` に送られ、`GET /api/cell?name=Data9&at=C3` の `input` が空。ほかのシートに打ってから、そのシートを `xcel delete-sheet` で消すと、`#status` に「シートが消されたので、そのシートに書いた 1 件の操作を元に戻せなくなった」
  - 狭い幅: `setViewportSize({ width: 390, height: 800 })` で、`#sheet-add` の左が最後のタブの右と同じ。タブを 6 枚にすると、タブが横に流れ「+」は `#tabs-wrap` の右端に残り、`document.documentElement.scrollWidth` は 390 のまま
  - 能力の確かめのブックは、複製で 1 枚目の名前を変えて保存と、1 枚目以外を消して保存を別々に行い、部品の足し外し、`xcel read` の式と値の違い、`xcel resave` の `same`、開き直した後の `/api/cells` を件数と真偽だけで比べる
- 3D 参照: `python3 -I .claude/skills/verify/make_3d_book.py <スクラッチ>/work` で `3d.xlsx`（Jan、Feb、Mar、Apr。A1 に 1..4、B1 に 10..40、名前 `Tot` が `Feb:Apr!$A$1`、Jan!C1 が `=SUM(Tot)`）を作って開く。`XCEL_PORT=<port> xcel set 3d.xlsx --sheet Jan D1 '=SUM(Feb:Apr!A1)'` の返事の `written[].after.formula` と `cells[].text`（9）を見て、`xcel set 3d.xlsx --sheet Mar A1 30`、`xcel delete-sheet 3d.xlsx Mar`、`xcel rename-sheet 3d.xlsx Apr 'Last S'`、`xcel delete-sheet 3d.xlsx Feb` の後に `GET /api/cell?name=Jan&at=D1` の `input` と `GET /api/cells?name=Jan&r=0&c=0` の値を見る。`xcel save` の後に `unzip -p 3d.xlsx xl/workbook.xml | rg -o '<definedNames>.*</definedNames>'` と `xl/worksheets/sheet1.xml` の `<f>` で綴りを見る
  - シート名をセルの番地に見える名前（`S2`、`S4`）にしない。`S2:S4!A1` は `S2`（今のシートのセル）から `'S4'!A1` への範囲と読まれ、3D 参照にならない。番地に見える名前の 3D 参照は `'S2:S4'!A1` と引用して書く
- シートの並べ替え: `python3 -I .claude/skills/verify/make_move_sheet_book.py <スクラッチ>/work` で `ms.xlsx`（Sheet1 に `SUM(Sheet2:Sheet4!A1)`、`SUM(Sheet2:Sheet6!A1)`、`SHEET()`、`SHEETS()`、`SHEET(Sheet5!A1)`、`SHEETS(Sheet2:Sheet4!A1)`、`SUM(Tot)`、下流の `A1*10`。Sheet2..Sheet6 の A1 に 2..6、末尾に隠した Hid。名前 `Tot` が `Sheet3:Sheet5!$A$1`、`_xlnm.Print_Area` が localSheetId 2、`LocalN` が localSheetId 6、`workbookView` の `activeTab="3"` と `firstSheet="1"`）と、隠したシートが見えるシートの間にある `hid.xlsx`（A、H1、B、C、H2、D。H1 と H2 を隠す）と、それぞれの `.orig.xlsx` を作る。流れは `.claude/skills/verify/sheet-move/` にあり、どれもブックを書き換えるので、流すたびに作り直してサーバーを起動し直す。`<木>` は release でビルドした木（`_build/` を持つ）
  - CLI と HTTP、3D 参照と SHEET の値、base: ms.xlsx を開いたサーバーで `.claude/skills/verify/sheet-move/f1_cli_http.sh <木> <スクラッチ>/work <ポート>`。`OK`/`NG` の行を出し、NG があれば 1 で終わる。`move-sheet` の位置は 1 から、返事の `from_index`、`to_index` と HTTP の `to` は 0 から数える。端の入れ替えで書き換わった 3D 参照と名前（`Tot`）は、並べ戻しても元の綴りに戻らないので、流れの期待値は前の手の結果を引き継ぐ
  - 保存: 作り直した ms.xlsx を開いたサーバーで `.claude/skills/verify/sheet-move/f2_save.sh <木> <スクラッチ>/work <ポート>`。`<sheet>` の順、`localSheetId`、`activeTab`、`firstSheet` が同じシートを指すかを見る。続けて `python3 -I scripts/xlsx-validate.py --baseline ms.orig.xlsx ms.xlsx`
  - 画面: 作り直した ms.xlsx を開いたサーバーで `node .claude/skills/verify/sheet-move/f3_tabs.js <木> <ポート> <スクラッチ>/work <画像の置き場>`（ドラッグ、5px 未満の押し、Esc、窓の外で離す、両隣の隙間、メニューの左右と端の無効、focus、⌘Z と ⌘⇧Z と帯のボタン、CLI の move-sheet の知らせ、コピーの点線、行の挿入の元に戻す）。作り直してから `f4_undo_3d.js`（端を入れ替えた並べ替えは歩を積まず帯に「元に戻せない」が出て ⌘Z はその前の歩を戻す。端を入れ替えない並べ替えは ⌘Z で並びと値が戻る）。作り直してから `f6_refresh.js`（CLI と画面の並べ替えと、CLI の 3D 参照の端のシートの削除の後に、今のシートの格子が `/api/cells` を取り直すか。`performance` の resource の数と画像で見る）。hid.xlsx を開いたサーバーで `f5_hidden.js`（落とし先と、ドラッグとメニューの直後の focus と ⌘Z、⌘⇧Z、Ctrl+Y）。f3 のドラッグは、3D 参照の端を入れ替えない並べ替え（Sheet6 を内へ）にしてある。端を入れ替える並べ替え（Sheet2 を Sheet4 より後ろへ）は返事の `undoable` が偽で、元に戻すの歩を積まないため。引数は f3 と同じ。画像は `<画像の置き場>/*.png`、撮った状態は `shots.tsv`（版は環境変数 `XCEL_VERIFY_REV`）
  - タブは `page.getByRole("tab", { name, exact: true })`、メニューの項目は `#tab-menu [data-act=left]` と `[data-act=right]`（端では `aria-disabled="true"`）、落とす所の線は `#tab-drop`（`hidden` で見る）、動かしているタブはドラッグの間だけ `data-dragging` を持つ、ほかの書き手の知らせは `#notice-text`（CLI からは「Claude が シート X を移した」）。ドラッグは `page.mouse` の `down`、`move`（`steps` を付けて 5px を越える）、`up`。ドラッグとメニューで移した後は focus が移したタブに残る。⌘Z を確かめるときは、focus を動かさない場合（タブのキーの受け手）と `#editor` に focus してからの場合（格子のキーの受け手）を分けて見る
  - 窓の外で離す: playwright の `mouse.up` は窓の外の座標（y が負）でも `pointerup` を届け、落としたことになる。`pointerup` の届かない場合は、`page.evaluate` で `PointerEvent` の `pointerdown`（タブ）、`pointermove`（`buttons: 1`）、`pointermove`（`buttons: 0`）を合成して見る（f3 の e）
- 人の変更: 画面でセルを直すと `xcel changes <ブック>` に `before` と `after` が出る。`xcel set` で書いたセルは出ない。画面で書いて元に戻したセルも出ない
- 人の削除の記録: `x-xcel-client` を付けた `/api/rows/delete`、`/api/cols/delete`、`/api/cells/delete` の後に、`xcel changes` の `removed`（`range`、`shift`、`cells`、`more`）と、`#REF!` か端が縮んだ式の `changes` を見る。セルの削除の `undo` は `/api/cells/insert`（400 になる）でなく、`shift` が up なら `/api/rows/insert`、left なら `/api/cols/insert` へ送る。人の書き込みかは `x-xcel-client` のヘッダーだけで決まる（本文の `client` は読まない）。人の移動を記録させるには、`/api/move` にもヘッダーを付ける。人の削除を元に戻した後に、ヘッダー無しの同じ削除を送り、`changes` が空かを見る
- 表の列の名前の変更: python3 の zipfile で、表 Sales（A1:B3、見出し a と b。`xl/tables/table1.xml` と、シートの rels と `tableParts`）と、D1 `=SUM(Sales[b])` を持つブックを作る。`xcel set <ブック> --sheet S B1 c` の返事と `event: change` に `renamed` が付く。`x-xcel-client` を付けた `/api/set` では、`xcel changes` に D1 の前と後の綴りが入り、CLI の set では入らない。画面で表の外の空のセルを押して F2 を押し、`=SUM(Sales[b])` まで打ったまま CLI で見出しを変えると、`#editor` の value が新しい名前になる。閉じていない `=SUM(Sales[b` なら文字は変わらず、`#status` に知らせが出る。表の名前は `T1` のようなセルの番地に読める名前を避ける
- playwright-cli: `eval` に「;」で区切った複数の代入を渡すと、エラーを出さずに効かないことがある。ページに値を置くときは `run-code "async page => { await page.evaluate(() => { … }) }"` を使う。F2 は今の中身の後ろに続けて打つので、式を新しく打つときは空のセルを選ぶ。`run-code` の中で `page.on('request', …)` を張ると、行の削除などの POST の後にセッションが「Session closed」で落ちることがある。送った本文は、fetch を包む init script（`window.__posts`）で読む
- 切れた SSE: SSE を 2 本つなぎ、1 本の curl を kill してから POST を送っても、返事が返り、残りの 1 本に change が届く（以前は返事が無く接続が切られていた）
- 画面: `playwright-cli -s=xcel open <URL>` で開き、`resize 1440 900`。サーバーを起動し直した後は `reload` で読み込み直し（js をビルドし直しただけでは、動いているサーバーは前の `app.js` を返す）、直した文言が画面に出たのを 1 つ見てから操作に入る。`#` の後だけ違う URL への `goto` は読み込み直さず、古い `app.js` のまま押す操作が時間切れになるだけで、原因は出ない。`playwright-cli` は今のフォルダに `.playwright-cli/`（トークン入りの URL が載るログ）を書き、セッションもそのフォルダに結び付く。リポジトリの直下でなく、スクラッチのフォルダで打つ。screenshot で次を見る。マウスの移動は `mousemove`（`mouse-move` は何も起きず、エラーも出ない）。`playwright-cli mousewheel` は、`--help` の順と違い、1 つめの数が縦、2 つめが横に効く。負の数は `mousewheel -- -9000 0` と `--` の後に書く。続けて打つと前のスクロールが効く前に次が届くことがあるので、間に `sleep 0.5` を置き、`scrollTop` を読んで確かめる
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
  - ⌘X: 同じブックの中の切り取りの貼り付けは `POST /api/move` を 1 回送る（`/api/set` は送らない）。C5:D5 を C8 へ貼ると、元は空で、動かした式はずれず、ほかのセルから C5 を指す式は C8 を指す。選択は C8:D8。Cmd+Z の 1 回で戻り（本文は返事の `undo`。書き手はヘッダーで名乗る）、Cmd+Shift+Z でやり直る。もう一度 Cmd+V を押すと `#status` に「切り取った範囲は 1 回だけ…」。切り取りは敷き詰めない（B2 を切り取って F12:F14 に貼ると F12 だけ）。別のシートへの貼り付けも 1 回の移動。結合の一部を動かすと 409 で断られ、何も変わらない。動かした後に、戻す先（元の範囲）へ CLI で書いてから Cmd+Z を押すと、`#status` に「移動を戻せなかった（409）: 移す先の … が、この本文を作った後に変わった…」。切り取った後に、ほかから行を足すか範囲を動かすと、点線が消え、Cmd+V で「切り取った範囲は 1 回だけ…」と断られる。ほかの画面（別のタブ）でも、`event: move` で値と結合が取り直される
  - 断り: `xcel merge sheets.xlsx --sheet Data K1:L2` の後に A1:B1 を J2 へ貼る、`xcel set sheets.xlsx --sheet Data XFC1 edge` の後に `scrollLeft = scrollWidth` で XFD3 を押して A1:B1 を貼る。どちらも `#status` に理由が出て、`version` は上がらない。`#status` は格子の右上に重なって出て、その下のセルを押せなくするので、右端は 1 行目でなく 3 行目を押す。上限は `--demo` で「範囲を消す上限」と同じ広い範囲を選び、Cmd+V で「…貼る範囲を小さく選び直す」、Cmd+C で「コピーできない…」
  - 編集中: A1 で F2、`Meta+a`、`Meta+c` でクリップボードは `1`、End、`Meta+v` で `#editor` が `11` になり、`/api/set` は送られない。Esc で A1 は 1 のまま
- 検索と置換: `python3 -I .claude/skills/verify/make_find_book.py <スクラッチ>/work` で `find.xlsx` と `find.orig.xlsx` を作る（S に Apple、apple pie、APPLE、pineapple、遠い A300 の apple far と、`=UPPER(A2)`、`=B2*2`、`=CONCAT("app","le")`。T に apple。件数はスクリプトの頭にある）。`xcel-serve` で開き `resize 1280 800`。列はどれも 64px、行は 20px で、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10
  - API: `GET /api/find?name=S&q=apple` の `hits[].at` は行の順に A1 B1 A2 A3 A4 B4 A300、`&case=1` で A2 A4 B4 A300、`&whole=1` で A1 A3 B4、`&in=formulas` で A 列の 5 件。`q` 無しと空、`in=bogus`、`case=2` は 400、無いシートは 404。`POST /api/set` で書いて保存していない値と、再計算した下流の値も見つかる
  - CLI: `xcel find <ブック> apple [--sheet S] [--formulas] [--case] [--whole]` は、そのブックを開いているサーバーがあれば保存していない書き込みも探し（`"source": "server"`）、無ければファイルを読む（`"source": "file"`）。`--sheet` を省くと T の A1 も出る。無いシートと引数の誤りは終了コード 1 と `{"error"}`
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
  - 帯の「フィルター」（`#fmt-filter`）と ⌘⇧L: `filter.xlsx` の A1 で押すと `GET /api/region?name=S&at=A1` の後に `/api/autofilter` へ `{"filter":{"range":"A1:C10","columns":[]},"expect":null,"base"}`。A2 から Shift で B5 なら A2:B5 で region を聞かない。H20 は region だけで POST が無く `#status` に断り。付いていれば `filter:null` と `expect`（`locked.xlsx` は `expect` 無し）。`cb.xlsx` の B6（結合）は A1:F12。判定は `aria-pressed` と `GET /api/sheet?name=S` の `filter`。⌘⇧L は `page.keyboard.press("Meta+Shift+l")`
- 見出しで丸ごと選ぶ、右クリックのメニュー、並べ替え（画面）: `make_filter_book.py` の `filter.xlsx` を開き `resize 1280 800`。行 r の見出しは `#scroller` の left + 20、top + 22 + 20(r-1) + 10、0 から数えた列 c の見出しは left + 46 + 64c + 32、top + 10。押すと `#addr` が格子の描く範囲の全部（`A3:AC3`、`B1:B210`）になる。Shift を押しながら押すかドラッグで広がる
  - メニューは `#line-menu` の `[data-act]`（行と列は insert、delete、hide、show、size。セルは cut、copy、paste、insert、delete、clear、sort-asc、sort-desc、comment、format。セルの insert と delete は同じ所に 2 段目を開き直し、その項目は rows と cols）。右クリックは `page.mouse.click(x, y, { button: "right" })`。見出しの dialog は `#size-dialog`（`#size-dialog-value`、`button[value=ok]`）。値は `/api/range?name=S&range=A1:C10` の `text`、隠れと大きさは `/api/sheet` の `hidden_rows`、`row_heights`、`col_widths` で見る
  - 並べ替え: B2 を押して Shift で A6（打つ先は B）、範囲の中を右クリックして「昇順に並べる」で `/api/sort` に `{"range":"A2:B6","keys":[{"col":"B","order":"asc"}]}`。1 つのセルはオートフィルターの範囲の中なら見出しを除いて並べ、外なら `#status` に「並べる行の範囲を選んでから並べ替える」。▼ のメニューは `#filter-asc`、`#filter-desc`
  - メニューの項目を押した後は focus が body に落ちる版がある。⌘Z を見る前に `document.activeElement` を確かめる
  - 行と列の操作の ⌘Z: 挿入、隠す、高さと幅（dialog、境のドラッグ、ダブルクリック）は ⌘Z で戻り、⌘⇧Z でやり直す。挿入の戻しは `/api/rows/delete`、隠すの戻しは `/api/rows/hidden` を送る。CLI で 3:5 を先に隠してから 2:6 を隠して ⌘Z すると `hidden_rows` は `[2,3,4]` に戻る。挿入の後に `xcel insert-rows … --sheet S 1` を打ってから ⌘Z すると、何も送らず `#status` に文が出る。削除の ⌘Z は返事の `undo` を `/api/cols/insert`（`"deleted"` 付き）で送り返す（下の「行と列の削除の元に戻す」）
  - セルのメニュー: 項目は `page.locator("#line-menu [data-act=copy]").click()` で押す。区切りは `#line-menu > hr.menu-sep`、キーの手がかりは `.fmt-eg`、`aria-keyshortcuts` は `Meta+C Control+C` の形。`can_format` が偽のブック（`cb.xlsx`）では「セルの書式…」（format）が出ない。切り取り、コピーの確かめは「コピーと貼り付け」と同じで、メニューの切り取りからメニューの貼り付けで `/api/move` が 1 回
  - メニューの貼り付けは `navigator.clipboard.read` を使うので `clipboard-read` の許可が要る（⌘V の paste イベントは要らない）。断りは別のセッションで `page.context().clearPermissions()` の後に `reload` して押すと、`#status` に「クリップボードを読めなかった（… Read permission denied.）。⌘V で貼り付けてください」。許可を聞いている間の選び直しは、`page.evaluate` で `navigator.clipboard.read` を `setTimeout` で 1.5 秒遅らせる形に包んで作る（reload で外れる）
  - セルの書式…: 1280 では `#fmt` に `open` が付かず focus が `#fmt-bold`。390 では `#fmt` に `open`、`#fmt-toggle` の `aria-expanded` が true で focus が `#fmt-bold`
- フィルのハンドル: `make_style_book.py` の `styled.xlsx`（A:L は 89px、M から 64px）を開き `resize 1280 1000`。元のセルは `XCEL_PORT=<port> xcel set styled.xlsx <番地> <値>` で書く（`2026/12/5` は日付の形式になり、`/api/range` に `date: true` が付く）。A20:L20 に 5、2026/12/5、Mon、MON、月、1月、第4四半期、Item1、Item09、abc、TRUE、`=M20` を、A26:D27 に 1/3、0.1/0.2、Mon/Wed、1/a を置き、`xcel format styled.xlsx A20 --bold --fill '#FFFF00'` で書式を付ける。ハンドルは選んだ範囲の右下の角（列の右端、行の下端）で、`page.mouse.move` で乗ると `#scroller` の `style.cursor` が `crosshair`。`mouse.down`、`move` を 2 回、`mouse.up` で引く。送った本文は init script の `window.__reqs` で読む
  - ハンドルのダブルクリック（`page.mouse.dblclick` を角の 1px 内側で）: 左の列、すぐ下が空なら右の列の、値の続く所まで下へ埋め、`/api/set` を 1 回送り、`#addr` が元と埋めた範囲を合わせた範囲になる。埋める範囲は `GET /api/fill-down` が返す。隣の列の値が 1 行で切れるなら 1 行だけ、左右が空なら何も送らない。編集中は何もしない。Cmd+Z 1 回で戻る
  - A20:L20 を L23 まで下へ引くと、`/api/set` が 1 回だけ送られる。21〜23 行は 5、12/6〜12/8、Tue、TUE、火、2月、第1四半期、Item2、Item10、abc、TRUE、`=M21` などになり、A22 の `format` は A20 と同じ。`#addr` は A20:L23、数式バーは A20 の中身。⌘Z 1 回で全部空に戻る。A26:D27 を 30 行まで引くと 5,7,9、0.3（`/api/range` の `value` が 0.3 ちょうど）、Fri,Sun,Tue、1,a,1。A33:A34（1,3）を上へ引くと -1、-3、F39:G39（5,3）を左へ引くと 7、9。B20:C20 を上へ引くと 12/4、Sun
  - 向き: 右へ 2 列、下へ 2 行のように同じ数だけ動かすと縦。元の中で離すと何も送らない。編集中は四角が描かれず、カーソルも変わらない
  - 格子の端の外: 格子の下の端の外へ引いて押したままにするとスクロールし、離すと格子の描く範囲の最後の行まで 1 回で書く（`filter.xlsx` の A10 から外へ引いて A11:A210）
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
  - 確かめている間: `/api/validate` を遅らせるのは、fetch を包む init script の `window.__delay`（`page.route` で待つと、セッションごと閉じる）。B3 に「無い」を打って Enter、すぐ B4 を押して「x」を打つと、dialog の答えの後も B4 の編集が「x」のまま続く（x も B 列の規則に合わないので、Enter で B4 の断りがもう一度開く。書けることは合う値の「完了」で見る）。再試行は B3 に戻らず、`#status` に知らせ（`web/validation_ui.mbt` の `unreturned_text`）が出る。B3 に「無い」を打って Enter、返事の前に B3 へ戻って「y」を打って Enter すると、前の断りの dialog は出ず（出ても答えで書かず）、B3 は「y」。キャンセルは `#addr` を B4 のまま動かさない。続けて 2 つのセルに合わない値を打つと、dialog が 1 つずつ順に開く。dialog の文の頭には、どのセルに何を打った断りか（`web/validation_ui.mbt` の `Typed::label`。別のシートのセルはシートの名前も付く）が出る。返事を待つ流れは、待ちを `Date.now` でなく回数で数え、`caffeinate -i` を付けて流す（機械が眠ると時計が跳び、返事の前に読んで落ちる）。B3 へ戻る操作は、前に B3 を押してから 600ms 以上空ける（続けて押すとダブルクリックになり、B3 へ移らない）。Enter の後を待たずに A 列の空のセルへ続けて 5 つ打つと（`keyboard.type` と `press("Enter")` を間を置かずに）、5 つとも書かれる。編集を終えた直後の押し: `node .claude/skills/verify/editor_press.js <port> ~/.cache/xcel/token 10`（valid.xlsx。rAF を `RAF_DELAY`（既定 500）ms 遅らせ、Enter の直後、描画が editor を外す前に B3 を押す）。押しは前のセルの上に残った editor が受けるが、毎回 B3 が選ばれ、続けて打った「未着手」が B3 に書かれる（1 行ごとに「B3 B3=未着手 editor」）。直す前は B4 に書かれた。`page.route('**/api/validate?**', r => r.fulfill({status: 500, body: "{}"}))` では dialog を出さずに書き、`#status` に「入力規則を確かめられなかった: （500）」が残る。A3 で打ち始めてから `xcel set-validation valid.xlsx --sheet V '{"ranges":["A2:A6"],"type":"list","source":"\"p,q\""}'` で規則を足し、Enter で `/api/validate` が呼ばれて dialog が出る
- リンク（HYPERLINK の式）: `python3 -I .claude/skills/verify/make_link_book.py <スクラッチ>/work` で `link.xlsx`（One の A1 https、A2 mailto、A3 `#Two!C5`、A4 javascript:、A5 URL の文字だけ、A6 隠れたシート Hid、A7 `#two!B9000`、A8 `#D2`。Two と隠れた Hid）を作り、`resize 1280 800`。列はどれも 64px、行は 20px で、0 から数えた列 c、行 r のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20r + 10。開いたときに Two が選ばれていることがあるので、先に One のタブを押す
  - API: `GET /api/cell?name=One&at=A1` の `link` が評価した行き先。A5（文字だけ）には無い
  - 画面: `context.addInitScript` で `window.open` と `HTMLAnchorElement.prototype.click` を包んで呼ばれた URL を `window.__opened` に残し、`reload` してから押す。行き先は塊（`/api/cells`の`links`）が持ち、押した操作の中で開くので、`/api/cell` を遅らせても ⌘-クリックの直後に開く。⌘ は `keyboard.down("Meta")`、押す、`keyboard.up("Meta")`。⌘ 無しの押しは何も開かない。A1 は `window.open(url, "_blank")`、A2 は a 要素の click、A3 は Two のタブが選ばれ `#addr` が C5、A8 は One のまま D2、A7 は Two の格子を B9000 まで描き直して B9000 を選ぶ。A4 は `#status` に「javascript: のリンクは開かない…」、A6 は「…のシート（Hid）が無いか、隠れている」が出て、次にセルを押すと消える。B1 に打っている途中の ⌘-クリックは、打った文字を確定してから移る
  - リンクの札（`#link-card`）とカーソル: `compare/lib.js` の `Ctx` を使う Node の流れで、`mouse.move` で載せて `#link-card` の `hidden` と `.link-to`、`#scroller` の `style.cursor` を読む。⌘ は動かさずに `keyboard.down("Meta")` と `up` を送り、窓を離れるのは `window.dispatchEvent(new Event("blur"))`。ポインタを動かさずにシートを替えるときは、タブを `page.evaluate` の中の `el.click()` で押す（`mouse.click` は指をタブへ動かす）。Mac の外の綴りと Ctrl は、別の context の `addInitScript` で `Navigator.prototype.platform` を `Linux x86_64` に差し替えて見る。`xcel merge` は HYPERLINK の式のセルを「配列数式かこぼれる式の範囲に掛かる」で断るので、結合の札は値の文字の URL のセルを結合して見る
- ハイパーリンクの部品、値の文字のリンク、`/files/`: `python3 -I .claude/skills/verify/make_links_book.py <スクラッチ>/work` で `work/book/links.xlsx`（Main に部品の外の URL、`notes/a.md`、location、範囲 E5:F9、Target と location の両方（`page.html#frag`）、値の文字の URL と相対パス。Big に 2 つ以上の塊に掛かる A1:AH70）と、`notes/a.md`、`page.html`（スクリプト入り）、`secret.env`、フォルダの外と中を指す symlink を作る。画面の新しいタブは `context.on("page")` で捕まえ、外のサイトは `context.route` で手元で返す。`/files/` は `/api/book` の Set-Cookie（`xcel-<port>`）の cookie で、`curl -b "xcel-<port>=$(cat ~/.cache/xcel/token)"` で叩く（トークンは画面にも報告にも出さない）。`..`、`%2e%2e`、symlink は `--path-as-is` を付ける。`xcel read` の `link` は部品のセルだけに付く。行の挿入とシートの名前の変更の後、read の`link`の位置と`#新しい名前!B3`が動き、画面も動いた位置で開く
- xcel read を、サーバーを通さずにファイルで読ませるには、どのサーバーも開いていないパスへブックを写して読む（`XCEL_PORT` を変えても、そのブックを開いたサーバーを見つけて聞く）
- 式の参照の色: `make_link_book.py` の `link.xlsx` を開き、One の E2 に `=SUM(A1:B3)+C5*Two!A1+a1+"D9"` を打つ。editor の写し（`document.getElementById("editor").__mirror` の `span`）が A1:B3、C5、Two!A1、a1 の 4 つで色が違い、`"D9"` と関数の名前は色が無い。格子には A1:B3 と C5 と A1（a1）に同じ色の枠が出て、Two!A1 は出ない。数式バー（`#input` の写し）も同じ色。Esc で写しが隠れ、editor の class から `ref-colored` が外れる
- 行と列の削除の元に戻す: `link.xlsx` の One で行 2 の見出しを右クリックして「行を削除」、⌘Z で `GET /api/cell?name=One&at=A2` が `mail` の式に戻り、⇧⌘Z で消え、もう一度の ⌘Z で戻る（2 回目の ⌘Z は、やり直しの返事の undo を送る）。Two の行 1 は `<hyperlinks>` に掛かるので、削除すると帯に「この削除は元に戻せない（<返事の undo_blocked>）」が出て、⌘Z は何もしない。One の C1 に書いてから行 5 を消し、`POST /api/sheets/rename`（`{"sheet": "Two", "name": "Two2"}`）で名前を変えた後の ⌘Z は、行の削除の歩を捨てて C1 の書き込みを戻す（帯に「元に戻せなかった（409）」が出ない）
- 関数の候補とヒント: One の H3 で `=su` を打つと、`#fn-suggest` に SU で始まる関数が辞書順に 8 件出て、1 つめが選ばれている（`aria-selected`）。↓ で 2 つめ、↑ で戻り、Tab で `=SUBSTITUTE(` になり、`.fn-hint` に `SUBSTITUTE(text, ...)` が出て `text` が太い。`A1,` を打つと `old_text` が太くなる。Esc で候補を閉じ、次に打つまで出さない。引数名の表（`src/formula/signatures.mbt`）に無い関数は、候補だけを出してヒントを出さない。`resize 1280 800` で R34 に `=VLOOKUP(` を打つと、`#fn-suggest` は editor の上に出て、`getBoundingClientRect()` の right が 1280 以下、ヒントは 1 行（高さ 30px ほど）
  - 面の位置は caret の下: 面の left が、欄の left + padding-left + caret の前の文字の幅（canvas の `measureText` に欄の `getComputedStyle().font` を当てて測る）と 1px ほどで合う。top は 1 行の欄なら欄の bottom + 2、⌥Enter の 2 行目なら欄の top + padding + 2 × line-height（editor は 14px、数式バーは 19.5px）+ 2。下に入らないセル（1280x800 の 33 行目）では、面の bottom が caret の行の top - 2 で、前の行に重なる
- Google の元の式: `link.xlsx` の One の F1 に `xcel set` で `=IFERROR(__xludf.DUMMYFUNCTION("=SPLIT(A5,"" "")"),"x")`、G1 に `=IFERROR(__xludf.DUMMYFUNCTION("""COMPUTED_VALUE"""),"y")` を書く。F1 を選ぶと数式バーの右の端に `#google-src` が「Google では =SPLIT(A5," ")」、G1 では「Google では配列の結果の一部」で重なり、E1 を選んだときと `#input` の `offsetWidth` が同じ。数式バーを押すか F2 で直している間は `display` が `none`、Esc で戻る
- 参照の色は 7 色で、緑を入れない（選んだセルの枠の緑と見分ける）。H3 に `=A1+B2+C3+D4+E5+F6+G7` を打ち、格子の枠が 7 つとも違う色で、どれも選んだセルの枠と見分けられるかを screenshot で見る
- セルの中の editor の幅: E2 に `=SUM(A1:B3)+C5*Two!A1+a1+"D9"` を打つと、`#editor` の `offsetWidth` が `scrollWidth` 以上で、`scrollLeft` は 0（式の頭が見える）。`=1+2` では列の幅（64）のまま。格子の右端の列で打つと、`#scroller` の右端で止まり、その先は横にスクロールする
- 行の版で古くなる歩: One の A1:A4 を右クリックのメニューで並べ替えた後、`POST /api/rows/insert`（`{"sheet": "Two", "at": 3}`）で Two に行を足すと、帯に「ほかで行、列、範囲かシートが動いたので、その前に行った 1 件の操作を元に戻せなくなった」が出て、⌘Z は 409 にならない。版を持たない移動（⌘X と ⌘V）の歩は残り、⌘Z で戻る
- 参照の差し込み: 同じ `link.xlsx` の One の E5 で `=` を打ち、ArrowUp と ArrowLeft で `=D4`、Shift を押しながら ArrowDown と ArrowRight で `=D4:E5`。`+` を打って B2 を押すと `=D4:E5+B2`、続けて A7 から C9 へドラッグすると B2 が `A7:C9` に置き換わる。F4 で `$A$7:$C$9`、もう一度で `A$7:C$9`。どれも `#addr` は E5 のまま。値は `#editor` の `value` と `selectionStart` で見る。Enter で `GET /api/cell?name=One&at=E5` の `input` が同じ式。`=A1` の後ろ（演算子の後ろでない）の矢印は caret を動かし、セルを押すと確定する
  - 押して差し込んだ後のダブルクリックは式を残す（G2 で `=1+` を打って B2 をダブルクリックすると `=1+B2`）。数式バーで `=SUM()+1` の `(` の後ろに caret を置き、A1 から B3 へドラッグすると `=SUM(A1:B3)+1` で、focus は `input` のまま。F2 で直している式（`=1+2` の 2 を消した後）の矢印は caret を動かす。文字の `A1` で F4 は何もしない
- キーでの移動: `python3 -I .claude/skills/verify/make_nav_book.py <スクラッチ>/work` で `nav.xlsx`（値の並びはスクリプトの頭にある。2 行と 1 列を固定、H 列と 20〜21 行が非表示、結合 B30:C31、最初の塊の外の A150 と AQ1）を作って開き、`resize 1280 800`。格子は 350 行 × 69 列（最後は A350、BQ1）。列はどれも 64px、行は 20px で、スクロールが 0 なら 0 から数えた列 c（I より右は c - 1）、1 から数えた行 r（22 行より下は r - 2）のセルの中心は `#scroller` の left + 46 + 64c + 32、top + 22 + 20(r-1) + 10。判定は `#addr` の `textContent` と `#scroller` の `scrollTop`、`scrollLeft`
  - API: `GET /api/edge?name=N&at=A1&dir=down` が `{"at":"A5"}`。端は画面で切る前の番地（A150 の down は `A1048576`、AQ1 の right は `XFD1`）。読めない at、dir は 400、無いシートは 404
  - ⌘↓ を A1 から 1 回ずつ: A5、A7（`=""` は値あり）、A10、A15、A30、A150、A350（格子の下の端）。⌘→ を A1 から: E1、G1、J1（非表示の H1 を飛ばす）、AQ1、BQ1。Control でも同じ。C17 から C19、C25。D10 から D30（非表示の行の D20 を飛ばす）。C28 から結合に着くと `#addr` は B30（結合は左上だけを出す）で、続く ⌘→ は D30。返事は速いので、1 回ごとに `#addr` が 300ms 変わらなくなるまで待つ
  - ⌘⇧矢印: A1 から ⌘⇧↓ 2 回で `A1:A7`、続く ⌘⇧→ は動く角 A7 から格子の右端までで `1:7`（格子の幅の全部は行の形で出る）。B5 から ⇧PageDown は結合 B30:C31 を含むので `B5:C39`
  - 素早く押す: 返事を待たずに `keyboard.press` を続けても、local では返事が先に返ることがある。控える道を通すには、fetch を包む init script（「コメントのパネル」の形に `if (window.__delay && String(u).includes(window.__delay)) return new Promise(r => setTimeout(r, 800)).then(() => f(u, o));`）を張って `reload` し、`window.__delay = "/api/edge"` にしてから押す。3 回押した直後の `#addr` が A1 のままで、3 秒後に A10。待つ間にセルを押すと、返事と控えを捨てて押したセルに残る
  - 待つ間のふつうの矢印、Shift+矢印、Enter、Tab も控え、返事の後に押した順に当てる。`window.__delay = "/api/edge"` で値の続く A1:A20 の A1 から ⌘↓ → を押すと、押した直後の `#addr` は A1、返事の後は B20。⌘↓ ⌘↑ → は B1。待つ間に文字を打って編集を始めると、返事と控えを捨て、editor は打ち始めたセルに残る
  - Tab の後の Enter: B2 で `a` Tab `b` Tab `c` Enter と打つと B3（最初に Tab を押した列の次の行）。打たずに Tab Tab Enter でも同じ。Tab の後に矢印かセルを押すか、Shift+Enter を押すと、覚えた列を忘れる
- セルの中の改行: `styled.xlsx` の B15 で `abc` を打ち ⌥Enter（⌃⌥Enter も）、`def`、Enter。`/api/cell` の input が `"abc\ndef"`、`/api/cells` の flags に 32（FLAG_WRAP）が立ち、Cmd+Z 1 回で値と flags が戻る。画面で確定すると行が中身に合わせて伸びる（下の「行を中身に合わせる」）。行が 20px のまま下の行の def だけが見える形は、`XCEL_PORT=<port> xcel set styled.xlsx B15 $'abc\ndef'` で作る（エージェントの書き込みは行を伸ばさない）。上のセル（B14）に `Mgjy above` を置き、B15 の字の欠片が B14 に描かれないことを拡大した screenshot で見る。`XCEL_PORT=<port> xcel row-height styled.xlsx --sheet S 15 30` で 2 行が下揃えに見える
  - 数式バーは、focus している間だけ改行のある中身の行の数（6 行まで、その先はスクロール）に伸びて格子の上に重なる（`#input.multi`、`rows`）。`#band` と `#scroller` の矩形は変わらない。格子を押すと 1 行に戻る
  - 広げるボタン: focus していない数式バーに改行のある中身が出ると、右の端に `#bar-more`（`page.getByRole('button', { name: '数式バーを広げる' })`）が出て、`#input` の padding-right が 28px になる。改行の無いセルでは `hidden`。押すと focus が `input` に移り（`selectionStart` 0）、`rows` が行の数、ボタンは `hidden`。数式バーに focus があるとボタンは隠れるので、Tab の順（F6 の後 `tab-0`、`sheet-add`、`comments-toggle`、`input`、`fmt-bold`）には入らない。セルの editor で ⌥Enter を打っている間もボタンは出る
- 行を中身に合わせる: `python3 -I .claude/skills/verify/make_fit_book.py <スクラッチ>/work` で `fit.xlsx` と `fit.orig.xlsx`（S の行 5 は `customHeight` の 30pt、行 6 は `customHeight` の無い 18pt、A2 に折り返しの 3 行）を作って開き、`resize 1280 800`。列はどれも 64px、行は `GET /api/sheet` の `row_heights`（ポイント。× 4/3 で px）を足して行の位置を出す。B9 で `abc` ⌥Enter `def` ⌥Enter `ghi` Enter で `row_heights` に `[8,36]`（48px）、⌘Z 1 回で値と高さが両方消え、⌘⇧Z で両方戻る。行 5 には 4 行を打っても 30 のまま、行 6 は 36 に伸びる。`xcel row-height fit.xlsx --sheet S 11 20` の行と、見出しの境をドラッグした行も伸びない。`xcel set fit.xlsx C3 $'l1\nl2'` は行を変えない。打った後に `xcel row-height` で同じ行を変えてから ⌘Z を押すと、値だけ戻り高さは残る。`xcel save` の後の `unzip -p fit.xlsx xl/worksheets/sheet1.xml` で、伸ばした行は `<row r="9" ht="36">`、手で決めた行は `customHeight="1"`
  - 行が動いた後の ⌘Z: B9 を伸ばした後に行 3 の見出しを右クリックして `#line-menu [data-act=insert]`、⌘Z 2 回で挿入、値と高さの順に戻る。`XCEL_PORT=<port> xcel insert-rows fit.xlsx --sheet S 3` の後の ⌘Z は、ずれた先のセル（D12 に打ったなら D13）の値だけを戻し、高さは残し、`#status` は空。伸ばした行より下への挿入でも高さは残る。⌘X と ⌘V で別の範囲を動かした後は、⌘Z 2 回で移動、値と高さの順に戻る
  - 境のダブルクリックと行の見出しの右クリックの `#line-menu [data-act=fit]`（「高さを中身に合わせる」）: 行 2（A2 に折り返しの 3 行）は `{"heights":[{"at":1,"height":36,"expect":<今の高さか null>,"fit":true}]}` を 1 回送り、`row_heights` が `[1,36]`。手で決めた 30pt の行 5 に折り返しの 3 行を書いてから合わせると 36 の中身に合わせた高さになり、`xcel save` の後の `<row r="5">` に `customHeight` が無い。文字が 1 行だけの行は `"height": null`（既定）に戻る。⌘Z 1 回で高さと種類が戻る。行を丸ごと選んだ中の境なら選んだ全部を `heights` の並びで送る。行を千の塊ほど（`1:70000` など）選んで合わせると、送らずに `#status` に「選んだ行が多く、全部の列の文字を測れない」
  - HTTP: `POST /api/rows/height` に `"fit": true` で行 5（at 4）を送ると `skipped` に `"why":"custom"`。`"height": null` と fit、`/api/cols/width` の fit、`"fit": "yes"` は 400
  - 高さの送りを遅らせる、断るは、fetch を包む init script で `window.__delay = "/api/rows/height"`（1.5 秒）か、`window.__fail` に一致した URL へ `new Response('{"error":"boom"}', {status: 500})` を返して作る。遅らせている間の ⌘Z は返事の後に値と高さの両方を戻す。断られると `#status` に「書いた文字に合わせて行の高さを変えられなかった（500）: boom」が出て、⌘Z は値だけを戻す。`page.route` の中で `setTimeout` を待つと、セッションごと閉じる
  - 変換中の Enter は、`run-code` の中で `page.context().newCDPSession(page)` の `Input.imeSetComposition` と、`windowsVirtualKeyCode` 229 の `Input.dispatchKeyEvent` で作り、`Input.insertText` で確定する。変換中の Enter と ⌥Enter は書き込まない
  - Home、⌘Home: E5 で Home は A5、⇧Home は `A5:E5`。F12 で ⌘Home は B3（固定の外の左上）、⌘⇧Home は `B3:F12`
  - PageDown: 1280x800 で格子の高さは 720、見える行の長さは 720 - 22 - 40（固定の 2 行）= 658px。B5 から PageDown で B39、`scrollTop` 0 から 640、選んだセルは画面の同じ高さに残る。続く PageUp は B5 と `scrollTop` 0 に戻る（非表示の行の無い所でも、B40 から PageDown、PageUp で B40 に戻るかを見る）。⌥PageDown は B5 から U5、`scrollLeft` 1152
  - 打っている間: C3 で `abc` を打ってから ⌘←、Home、⌘↓、PageDown、⌘Home を押すと `#addr` は C3 のまま、⌘← と Home で `#editor` の `selectionStart` が 0。数式バー（`#input` を押して End、打つ）でも `#addr` は動かない
  - `/api/edge` の失敗は `page.route("**/api/edge*", r => r.fulfill({status: 500, …}))` で作り、`#status` に「端へ動けなかった（500）: …」が出る。`unroute` の後に、⌘矢印やふつうの矢印で動く、セルを押す、Shift で広げる、シートを替える、のどれでも消える
- 列の幅と行の高さと折り返しの check と fix（`check --profile report` の column-too-wide、too-many-lines、row-height-off、text-clipped、wrap-bottom-aligned）: `make_fit_book.py` と同じ部品（styles.xml の cellXfs に標準と `wrapText` の 2 つ）で、シート S と T のブックを python3 の zipfile で作る。S は `<cols><col min="1" max="1" width="120" customWidth="1"/></cols>`、A1 に全角 40 字（折り返さない）、C3 に長い半角の文と D3 に値、`<row r="5" ht="80" customHeight="1">` の B5 に 1 語、E7 に `s="1"` の 3 行の文と F7 に 1 語。T は何も当たらない 1 行。`--profile` 無しの check には 5 規則が出ない
  - 開いた直後の `check --profile report` は A:A（`width` 120、`limit` 48.14453125）、C3、5:5（`height` 80、`fit` null）、7:7（`fit` 36）、7:7 の wrap-bottom-aligned（`samples` F7）。E7（1 行ずつの 3 段落）は too-many-lines に出ない（改行で分けた段落ごとの行の数で数える）。閾値は `--max-col-chars 100` で A:A が消え、`--height-slack 5` で 7:7 が消える
  - `fix layout.xlsx --sheet S --rule column-too-wide,row-height-off,text-clipped,wrap-bottom-aligned` の `fixed` の `at` は A1、F7、A:A、C:C、1:1、5:5、7:7。text-clipped は先に列を広げ（上限は column-too-wide の limit、今より狭くしない）、C:C は既定から 38.2890625 になり、C3 は折り返さない。上限まで広げても収まらない文（K22 に長い英文、L22 に値）だけ、K:K が 48.14453125、K22 の折り返し、22:22 の高さになる。同じ列の 2 つの切れるセル（N24 と N25）は長いほうに合わせて N:N が 1 件（32.2890625）。幅は fit_col_width を通り、文字の幅に余り 7px（幅で 1.0）を足す。`xcel col-width … H fit` で `medium text here` の H は 15.14453125、全角 30 字の J は 48.14453125（上限と同じで column-too-wide は出ない）、画面の列の見出しの境のダブルクリックで `screen fit text` の M は 12.2890625。`--range H20`（全角 6 字、I20 に値）は H:H の幅だけ。`--dry-run` の `fixed` は本番から書式の直しの `style_before` と `style_after` を除いたものと同じ（当てたときだけ付く）。直した後の check の too-many-lines は 0 件。行の高さは 4.5 + 10.5 × 行の数 pt（2 行 25.5、3 行 36、5 行 57）。`xcel format … C3 --wrap --bold` の後の `row-height … 3 fit` は 5 行、57pt で、画面は「overflow」「s into the」と語の中で分け、空の行と空白から始まる行は無い。`--range C3` は C:C の幅だけ
  - 画面: fix の前後で `#spacer` の幅と高さが `/api/sheet` の `col_widths`（`[min, max, 幅]`、px は `floor(幅 * 7 + 5)`）と `row_heights`（`[行, pt]`、px は `round(pt * 4 / 3)`）の和（+46、+22）に合うか、`performance.getEntriesByType("resource")` の `/api/sheet?name=S` が増え、`performance.timeOrigin` が変わらない（読み込み直していない）かを見る。fix の 250ms 後の screenshot で、直した列（A、C）と行（1、5、7）が丸ごと、書式を直したセルが青い枠で光る。T を見ている間に S を fix すると、どちらの `/api/sheet` も取り直さない。A10 で打っている途中に A の幅が変わると、`#editor` は打った文字と focus を保ったまま新しい幅になる
  - 戻す: `fixed` の列の `before`（数。`null` は `default`）を `xcel col-width <ブック> --sheet S A:A <before>` に、行の `before.height`（`null` は `default`）を `xcel row-height <ブック> --sheet S <行> <height>` に渡すと、`/api/sheet` と `#spacer` が fix の前と同じになる。折り返しと縦の揃えは戻らない
  - 断る: fix の `--rule too-many-lines`（ほかの規則と並べても）、`--max-lines`、`--max-col-chars 0` と `abc`、`--height-slack -1`、`--sheet` 無しの `--range`、`--profile`。check の `--max-lines 0`。どれも終了コード 1、標準出力は空、標準エラーに `{"error"}`、版は変わらない。HTTP の `POST /api/fix` も `max_lines` を 400 で断る
  - 折り返した所の空白: 右揃え（`xcel format … --align right`）と中央の折り返すセルに `ab   cd   ef   gh` と `Aurora MySQL 3 with RDS Proxy` を書いて行を fit すると、行の端の空白は描かず、右揃えの字は列の右の端に揃い、左の端は切れない。段落の数え方は、`結論は短い。\n・項目一\n・項目二\n・項目三`（段落ごとに 2 行以下）が too-many-lines に出ず、`短い\nとても長い段落がここに続いて三行以上になる` が `lines` 5 で出る
  - 結合したセル: `xcel new m.xlsx` で作ったブックを開き、`xcel set m.xlsx --sheet Sheet1 --cells` で A1 に全角 23 字、A6 に 22 字、A3 に長い文を書き、`xcel merge` で A1:B1、A6:B6、A3:B4、`xcel format … A1:B6 --wrap`、`xcel row-height … 3 60`。check --profile report の too-many-lines は A1 が `lines` 3、A3（2 行の結合）が 7、A6 は出ない。row-height-off に 3:3 は出ない。`row-height … 1 fit` は 36、6 は 25.5、3 は既定（2 行の結合を数えない）。画面の行 1 の見出しの下の境（`#scroller` の top + 22 + 20）のダブルクリックも 36。`col-width … A 120` の後の `fix --rule column-too-wide --dry-run` は、結合したセルを折り返さず、1 行の結合の行 6 は 25.5 から既定に戻し、2 行の結合の行 3（60）は変えない。画面は折り返す結合を、結合した列と行の全部を 1 つの箱にして、その幅で行に分けて描く（A1:B1 は 3 行、2 行の結合の A3:B4 は箱の中で折り返す）。上、中央、右下の揃えも結合の箱で効く。行 3 を 15pt にして箱より文を長くすると、下揃え（既定）では末尾の行だけを描き、箱の外へ字の欠片を描かない。`--no-wrap` の結合は 1 行で、結合の右の端で切れる
- 文字の列の中の数（`check --profile report` の number-in-text-column と `fix --rule number-in-text-column`）: `xcel new n.xlsx` を開き、`xcel set n.xlsx --sheet Sheet1 --cells` で列ごとに置く。A1:A3 と A5 に文字、A6:A7 に数、A4 が空なら当たらず、A4 を埋めると `{"at":"A:A","count":2,"samples":["A6:A7"]}`。文字 4 つと数 2 つの C 列で、`xcel format … C6 --align right` の後は標準の C5 だけ。真偽と `=1/0` は数えない。日付（`2026/12/5`）は当たる。`'123`（数に読める文字）は数に数える（文字 2、`'7`、数 1 の列は 2 対 2 で当たらない）が、それだけでは当てない。`xcel hide-rows` で隠した行の文字は数えない。`--profile` なしと `--profile data` には出ず、`xcel rules` に `column`、`fix`、`["report"]` で出る。fix は `{"horizontal":"left"}` を当てて値を変えず、`--range C1:C9` は C5 だけ。`--rule number-as-text,number-in-text-column` は `'456` を 456 にして左揃え。揃えは `/api/cell` の `format.align` で見る。幅の狭い列の日付は左揃えでも `###`
  - 保存: `xcel save` の後に `unzip -p <ブック> xl/worksheets/sheet1.xml | rg -o '<cols>.*</cols>|<row [^>]*>'` で `width="48.14453125"`、`<row r="1" ht="25.5">`、`<row r="5">`（ht が外れる）。縦の揃えは `xl/styles.xml` の cellXfs に `<alignment vertical="top"/>` の xf が足される。折り返しは `/api/cells` の `xfs[<セルの 4 つ目>][2]` の 32、縦の揃えは `/api/cell` の `format.valign` で見る。起動し直した後もこれらと check の 0 件が同じ
- 範囲を消す上限: `--demo` で C2 を押し、`mousewheel 12000 0` と `mousewheel 0 3000` の後に Shift を押しながら右下を押す（C2:DG624 ほど）。Delete で帯（`#status`）に「消せるのは 10000 セルまで」が出て、版は変わらない
- 固定の境: `python3 -I .claude/skills/verify/make_freeze_book.py <スクラッチ>/work fz`（1 行と 1 列を固定したシート F、コメント C3、C5:E7、D12）。c2 を開き、`scrollLeft` を 124、`scrollTop` を 24 ほどにすると、C3 の印と c2 の破線は固定の行と列の側に描かれず、境で切れる。screenshot を `sips` で切り出して見る
- xwb に貼る: `xcel table <book> --sheet One --range A1:F12 --as xwb` は `{"type","head","rows"}` だけを返す。ブックを開いた `xcel-serve` があれば `POST /api/read` で聞くので、`xcel set` で書いて保存していない値も入る。xwb は既定のポート（4747）を会議で使っていることがあるので、`XWB_PORT=4891 ~/github.com/pomesaka/xwhiteboard/bin/xwb open <スクラッチ>/t.board.json --no-open` でスクラッチのボードを開き、docs/agent-guide.md の「xwb のボードに貼る」の例で貼る。`xwb ls`、`xwb check`、`xwb shot <board> <png>` で見て、終わったら `XWB_PORT=4891 xwb stop`
- 塊の取り方: `performance.getEntriesByType('resource')` で `/api/cells` の数を数える。開いた直後は見える塊だけ、スクロールして戻っても増えない、POST の後は見える塊の分だけ増える
- devicePixelRatio 2: `run-code` で CDP の `Emulation.setDeviceMetricsOverride`（`deviceScaleFactor: 2`）を、reload の後に送る（前に送ると reload で外れる）。CSS の幅が変わらないので resize が起きず、次に描くまで canvas は 1 倍のまま。`scroller.scrollTop = 1` で描き直させてから、`canvas.width` が `scroller.clientWidth` の 2 倍かを見る。`playwright-cli screenshot` は 1 倍で撮るので、にじみは `eval '() => document.getElementById("grid").toDataURL("image/png")'` の出力を PNG に戻して見る
- 速さ: 1 フレームごとに scrollTop か scrollLeft を足しながら、requestAnimationFrame の間隔と `window.__xcel.draws`（1 回の描画の ms）を集める。読み込みは `window.__xcel` の `layout_ms`、`first_paint_ms`（形を取ってから最初の描画まで）、`cells_ready_ms`（見える塊がそろうまで）。サーバーのメモリは `ps -o rss= -p <PID>`
  - 手順は `.claude/skills/verify/perf/` の 3 つを `playwright-cli -s=<セッション> run-code "$(cat <ファイル>)"` で流す（どれも reload から始め、数と時間だけを返す）。`open.js` は開くのを 5 回（`cells_fetch` は見える塊の数。描く前に `#scroller` が中身の高さまで伸びると、全部の行の塊を取って増える）、`scroll.js` は縦 200px、横 300px ずつ 1 フレームごとに端まで行って戻り、33ms を超えたフレームの数、描画の ms、塊を取った数と重なりの無い数、`sweep.js` はシート全体を見て回った後の、GC の後のヒープ（塊を捨てる上限 `chunk_cap` が効いているか）
  - 2026-12-06 に、619 行 × 686 列の能力の確かめのブックを 1440x900 で測った値: 開くのは塊 2 個で 22〜31ms、スクロールは 33ms を超えるフレーム 0、描画は 1 回 7ms 以下、同じ塊の取り直し 0、見て回った後のヒープは 8.7MB（捨てる前は 49MB）。機械が混んでいると揺れるので `uptime` を添える

- 構造化参照（Excel の表の`Sales[列]`）: Apache POI の公開のテストのブック（Apache-2.0、`~/.claude/tmp/xcel-calc/corpus/poi-src/repo/test-data/spreadsheet/`）の`StructuredReferences.xlsx`（表`\_Prime.1`が Table!A1:C7、Formulas から暗黙の交差）と`ExcelTables.xlsx`（表 TableName が G1:I4、名前 TableAsRangeName が`TableName[#All]`）を、スクラッチに写して開く。Excel の保存した値と比べるには、式のセルの`<v>`を外した複製を`xcel read`で読む（`xcel read`は揮発性でない式の保存された値を計算し直さない）。表の上に行、左に列を足した後に書いた構造化参照が、新しい範囲を読むかを見る。`DataTableCities.xlsx`は、グラフとピボットが Table シートを指すので、行と列の編集の確かめに使えない

## コメントとチャネル

コメントは`--demo`では保存も届けもしないので、xlsx のファイルを開いて確かめる（中身の無い小さなブックで足りる）。

チャネル（`xcel channel`）は、`python3 -I scripts/channel-e2e.py`で確かめる（release でビルドしてから）。Claude Code と同じ順の JSON-RPC（`initialize`、`notifications/initialized`、`tools/list`）を打ち、道具を宣言しない（`tools/list`は method not found）ことと、画面の「送る」から知らせが届き、CLI の`xcel reply`と`xcel resolve`で`/api/events`に`event: comment`が流れ、標準入力を閉じると終わるまでを 1 本で通す。`ok:`で始まる 1 行が出れば通った。チャネルがサーバーの届け先に加わるのは`notifications/initialized`を受けた後なので、手で打つときも`initialize`の後にその行を送る。手で起こすときは、`XCEL_CHANNEL_FORCE=1 XCEL_PORT=<port> xcel channel --root <ブックのフォルダ>` を子プロセスで起こし（python3 の `subprocess.Popen` で標準入出力をパイプにする）、標準入力に `initialize` と `notifications/initialized` の 2 行の JSON-RPC を書く。

スクリプトが通さないことは、手で確かめる。

- `XCEL_CHANNEL_FORCE`を外すと、`xcel channels`の`channels`の`listening`が`false`
- 入れたものの古さ（`xcel channels`の`stale`、チャネルの`kind: stale`の知らせ）: 本物の ~/.local と ~/.cache/xcel を避けるため、リポジトリの直下で`mise exec -- env HOME=<作業フォルダ>/home sh scripts/install.sh`を打ち、入れた`<作業フォルダ>/home/.local/bin/xcel-serve`と`xcel`を同じ`HOME`と空いた`XCEL_PORT`で起動する（トークンと`~/.cache/xcel/servers`の記録が作業フォルダの下に分かれる）。入れた本体は`<作業フォルダ>/home/.local/share/xcel/`の下の`xcel`、`xcel-serve`、`web.js`。中身の違う版は、本体に 1 バイト足したものを`.new`に書いて rename で置けば作れる（MoonBit の Mach-O は末尾に足しても起動する）。中身を変えない install.sh では`stale`は`false`のまま、xcel を置き換えるとチャネルが`true`で知らせが 1 件、web.js を置き換えるとサーバーが`true`
- `xcel comments <book>`、`xcel reply <book> c1 本文`、`xcel resolve <book> c1`が通り、別のブックを渡すと断る
- チャネルを kill した直後に送ると、`xcel channels`が空で、返事は`sessions: 0`と`unsent: true`（サーバーは落ちない）。サーバーを起動し直すと、チャネルは 2 秒ほどでつなぎ直す
- 壊れた`<book>.xlsx.xcel.json`（`{"version":2}`）では、サーバーは起動を断り、ファイルを書き換えない

### コメントのパネル（画面）

`make_comment_book.py` の `cb.xlsx` を、チャネル無しで開く。コメントは c1 One B2:C3 返事あり、c2 One B3 返事待ち（B3 は c1 と重なる）、c3 One E8 届いていない、c4 Two A1 解決済み、c5 Two C4 返事あり。送った本文は、開く前に `run-code 'async page => { await page.addInitScript(() => { const f = window.fetch; window.__posts = []; window.fetch = (u, o) => { if (o && o.method === "POST") window.__posts.push([String(u), o.body]); return f(u, o); }; }); }'` を張って `reload` し、`window.__posts` で読む。

- 帯の `#comments-toggle` に返事あり 2、届いていない 1。C2、B3（白抜き）、E8 の左上の角に横に長い 4 分の 1 の楕円の印があり、Two の A1 には無い。印は左揃えの文字の頭に掛からない（canvas の画素を色で分け、印と文字の画素が接しないかを dpr 1 と 2 で数える）
- 書く場所はセルの横に浮く枠 `#compose`（パネルの中には無い。パネルの書く欄はやりとりの「続けて書く」だけ）。書く入口は数式バーの番地の右の `#cell-comment` で、格子のセルには何も重ねない。コメントの無いセルを選ぶと「書く」、あるセルでは状態か件数を出し、押すとそのやりとり（2 件以上なら一覧）を開く。D4 を選んで `#cell-comment`、`press Meta+Alt+KeyM`、右クリックの「コメント」のどれでも、選んだ範囲の右に枠が開き（入らなければ左、390 では範囲の下）、`#new-label` が「D4 One に書く」、focus が `#new-text`。打って `Meta+Enter` で、`/api/comments` の本文の range が D4、枠が閉じて focus が `editor`、D4 に印が付き、`#cell-comment` が「届いていない」になる（チャネル無し）。1280 と 768 では、パネルが開いて D4 のやりとり（`#thread-title` が D4）を出し、focus は `editor` のまま（続けて矢印で `#addr` が動く）。パネルを閉じていても、ほかのやりとりか一覧を見ていても、送ればそのやりとりに替わる。390 ではパネルは開かない。格子の右の端のセル（パネルを開くと隠れる列）で送ると、送った範囲が見える所まで格子が動く
- 枠の閉じ方: Esc と `#compose-close` は閉じて、開く前に focus のあった所（`#cell-comment` から開いたならそこ、⌘⌥M なら `editor`）へ戻す。枠の外の mousedown は閉じて押した所へ。Tab で枠を出て矢印で選ぶ範囲を変えても閉じる。どれでも書きかけは範囲ごとに残り、その範囲を選ぶと `#cell-comment` が「書きかけ」と点（`.has-draft`）になり、開き直すと欄に戻る（ほかの範囲で開くと空）。書きかけは画面の中だけで、読み込み直すと消える。送っている間は閉じない。枠を開いたまま押した所が枠の下にあると、閉じずに枠の中を押したことになるので、外を押すときは枠から離れたセルを選ぶ
- やりとりを開いたまま、そのコメントと同じ範囲を選んで ⌘⌥M を押すと、枠は開かず focus が `#reply-text` へ移る
- 390 でやりとりを開いたまま、ほかのセルで枠を開くと、枠はパネルの上端より上に置かれ、入らなければパネルが下へずれる（`#comments` の `transform`）。パネルの見出し（戻る、範囲、解決にする、閉じる）が枠に隠れないこと。枠を閉じるとパネルは元の高さに戻る
- 送るのは同時に 1 つだけ: 枠から送っている間（`**/api/comments` の POST を止める route）、やりとりの `#reply-send`、`#resolve`、「送り直す」、解決の帯の「元に戻す」は `aria-disabled="true"` で薄く（opacity 0.5）なる
- `XCEL_PORT=<port> xcel reply cb.xlsx <id> <文>` で、開いているやりとりに返事が出て、帯が変わる。一覧（`#list [data-id]`）の並びは変わらない
- 返事が届いてもパネルの出し方は変わらない: パネルを閉じているときに `xcel reply` すると閉じたまま（帯の返事ありの数と角の印だけが変わる）。別のやりとりか一覧を見ているときは、そのまま（一覧なら行の状態だけが変わる）。打っている書く欄の文と focus はそのまま
- 続けて書く欄の書きかけはやりとりごと: c1 の `#reply-text` に打ち、送らずに c5 を開くと欄は空、c1 に戻ると打った文が戻る。戻る（`#back`）、解決にした後の一覧、書く枠から送って替わったときも同じ。送れたらその書きかけは消える。読み込み直すと消える。c5 で打ってから c1 を開いて送り、返事を遅らせている間（下の「送っている間の印」の `window.__delay` に `/api/comment/send`）に c5 を開くと、返事が届いた後も c5 の欄の文と focus はそのまま。送っている間は、どのやりとりの欄も `readOnly`（送るのは同時に 1 つだけ）で打てないので、打つのは返事の後に確かめる
- 送った後のパネルの開き方、返事が届いたときの出し方、続けて書く欄の書きかけは、`node .claude/skills/verify/flows/screen_comment_panel_open.js <木> <ポート> <ブックのフォルダ> <画像の置き場>` で 1 本で流す（作り直した `cb.xlsx` を開いたサーバーで。1280、768、390 の画像と `shots.tsv` を書く）。チャネル無しなので、送った直後のやりとりの状態は「返事待ち」でなく「届いていない」になる
- 一覧の空の案内（コメントが 1 件も無い、絞り込みで 0 件）は「コメントはまだ無い」などの 1 行だけで、書くボタンも書き方の説明も無い。コメントが 1 件も無いブックでは絞り込みを隠し、見出しの帯に「コメント」（`#list-title`）を出す。帯の `#comments-toggle` の `title` は `aria-label` と同じ文。右クリックの「コメントを書く」には ⌘⌥M が添えてある
- 1 件のセル（E8）でアドレスの右の `#cell-comment` に状態が出て、押すとやりとり。2 件のセル（B3）は「2件」で、押すと「このシートだけ」の一覧
- やりとりの「解決にする」で一覧に戻り、`#undo` に「〈範囲〉を解決にした 元に戻す」、印が消える。「元に戻す」で `{"id","reopen":true}` が送られ、印が戻る。一覧から Two のコメントを押すと、タブが Two に替わる
- 編集中の `Meta+Alt+KeyM` と `Meta+Alt+Shift+KeyM` は何もしない。`Control+Alt+KeyM` は開く
- 失敗: `route '**/api/comments' --status 500 --body '{"error":"x"}'` で新しいコメントを送ると、枠は開いたまま、枠の中の `#new-error` に「送れなかった x」が出て文が残る。続けて書くは `**/api/comment/send` で同じ。`unroute` で外す。サーバーを kill すると `#panel-banner` に「返事を受け取れていない」が出て、送ると「xcel-serve とつながっていない」。`GET /api/comments` に 500 を返して `reload` すると、一覧の場所に「コメントを読み込めなかった」と「読み込み直す」。サーバーを止めたまま `reload` すると、画面そのものが読めないので、読み込めない場合はこの route で作る
- 幅: 1280 と 768 はパネルが格子の右に並ぶ（768 は 320px）。390 は下から出るシートで、格子の上に重なる（高さは 60dvh、低い画面では 26rem まで、85dvh を超えない）
- 幅を変える境目（`#panel-sep`、role=separator）: `cb.xlsx` を `resize 1280 800` で開き、`localStorage.removeItem("xcel.panel-width")` の後に `reload`。境目の `boundingBox()` の中心から `page.mouse` の down、move を 2 回、up で引く。見る値は、開いているパネルの rect の width、境目の `aria-valuenow`、`aria-valuemin`、`aria-valuemax`、`aria-valuetext`、`localStorage.getItem("xcel.panel-width")`。格子が合わせて描き直されたかは、`#scroller` の rect の right がパネルの left と同じか、`#grid` の `width` が `#scroller` の `clientWidth * devicePixelRatio` か、`#grid` の 2d context で右端の 3px 内の画素の alpha が 0 でないかで見る。開いた直後は 384、左へ 200 で 584、窓の左端（x 2）まで引くと 880、右端（x 1278）で 320（最小。280 ではやりとりの見出しのシート名が切れた）。localStorage は離したときに書く。押して離すだけと右ボタンのドラッグでは書かない
  - キー: 格子の `editor` では Tab がセルを動かすので、境目には、パネルの見えている最初のボタンに focus してから Shift+Tab で来る（`:focus-visible` で `::after` が `--ring` の色になる）。← で +16、→ で -16、Shift で 64、Home は 320、End は 880 で、キーのたびに localStorage へ書く。Enter、a、↑↓ では幅も `#addr` も変わらない
  - 窓の幅: 好み 800 で `resize 1000 800` にすると幅 600、`aria-valuemax` 600、localStorage は "800" のまま。`resize 1280 800` で 800 に戻る。`reload` しても 800。720 では上限が 320。640 では境目が出て 320 で、639 と 390 では `getComputedStyle(#panel-sep).display` が none
  - 2 つのパネル: 800 のまま `#agent-toggle` を押すと `#agent-changes` も 800 で、そこで引いた幅は `#comments-toggle` で戻しても同じ
  - ダブルクリックで localStorage のキーが消え 384。localStorage が "abc"、"-5"、"12.5"、"0"、"" のときも、開くと 384 で `#status` は出ない
  - 格子のセルを押した後に境目を押しても `document.activeElement.id` は `editor` のままで、続けて打った文字は `#editor` と `#input` に入る（Esc で取り消す）
- 狭い幅のやりとり: 返事を `xcel reply` で 3 つ足した c1 を 390x480 と 390x700 で開き、`#reply-form` の上端と、下までスクロールした `#thread-body` の最後の子の下端を比べる（下端が上端以下なら覆っていない）。639 以下は `#reply-form` が display:grid で、送るが書く欄の右に並ぶ。640 以上は flex で、送るは書く欄の下
- xlsx のメモの札（`#note-card`）: メモの部品は `make_placed_book.py` の作り方で持たせる。結合の中のどのセルにポインタを載せても、左上のセルのメモが出る。札は検索の面（`#find`）とパネル（`#comments`）より下に重なり（z-index 1）、格子の右に収まらなければセルの左に出る。札を出したままパネルを開け閉めすると、待つだけで札が置き直される。札は `pointer-events:none` なので、重なり順は `elementFromPoint` でなく `getComputedStyle(...).zIndex` と画像で見る。上の端は列の見出しの下（`#scroller` の top + 22）で止まり、セルを押して選ぶとセル全体が見えるまでスクロールするので、半分隠れた状態は選んだ後にスクロールして作る
- 1 セルを選ぶと、印は選択の枠の上に描かれる。やりとりを開くと範囲に破線が出て、一覧に戻ると消える
- 返事の中の番地: `xcel reply cb.xlsx c1 'C3 と Two!A1:B2 を直した。Other!A1 と ISO9001 と Q300 は拾わない'` → やりとりの Claude の文で `C3` と `Two!A1:B2` だけが `button.ref`（下線）になる。シート名の無い番地は、コメントのシートの使っている範囲（`GET /api/region` の `used`）の内だけで、`ISO9001` と `Q300` は One の範囲の外なので拾わない。`xcel set cb.xlsx --sheet One Q300 x` の後は `Q300` も下線になる（版を上げる event で範囲を取り直す）。`C3` を押すと One の C3 が選ばれ（`#addr`）、`Two!A1:B2` を押すと Two のタブが開いて A1:B2 が選ばれる。シート名の無い番地は、コメントのシートの番地（Two を開いたまま c1 の `C3` を押すと One へ移る）。人の文の番地はボタンにならない。Tab でボタンに focus が来て、Enter で移る。移った後の focus は `editor` で、続けて ↓ で `#addr` が動く。390 ではパネルが閉じ、移った先のセルが見える
- 返事の変えた範囲: `xcel reply cb.xlsx c1 '直した' --changed 'D6:D8,Two!B3'` → やりとりの Claude の返事の下に「変えたセル」と `D6:D8`、`Two!B3` のボタン（`.changed-ref`。コメントのシートの範囲はシート名を付けない）。`Two!B3` を押すと Two のタブが開き、B3 が選ばれて光り、focus は `editor`、390 ではパネルが閉じる。`--changed 'Nope!A1'` と `--changed D0` は終了コード 1 で断られ、やりとりは増えない。`POST /api/rows/insert`（`{"sheet":"Two","at":0,"count":2}`）の後、`GET /api/comments` の c1 の返事の changed は `Two!B5`、保存の前の `cb.xlsx.xcel.json` はディスクの番地の `B3` のまま。Two の行を範囲ごと消すと、その範囲だけが返事から落ちる
- 送っている間の印: 返事を遅らせるには、上の fetch を包む init script に `if (window.__delay && String(u).includes(window.__delay)) return new Promise(r => setTimeout(r, 4000)).then(() => f(u, o));` を足し、`eval '() => { window.__delay = "/api/comment/resolve"; return 1; }'` を打つ。「解決にする」を押した直後に `#resolve` だけが `aria-busy="true"` で、`#reply-send` は付かない。`run-code` の `page.route` で `setTimeout` を待つ書き方は、セッションごと閉じたので使わない

### 帯の知らせとエージェントの変更の一覧（画面）

ほかの書き手（CLI、ほかの画面）が見えていない所を変えると、帯に知らせ（`#notice`、role=group「ほかの書き手の変更」）が出る。見えている所の変更は光るだけで、知らせは出ない。python3 の zipfile で 2 枚のシート（S は A1:A60 に 1..60、T は A1 に 1）のブックを作り、`resize 1280 800` と `resize 390 800` で開く。書くのは `XCEL_PORT=<port> xcel set book.xlsx --sheet S A300 x`。行は 20px、列の見出しは 22px なので、選んだセルの行 r の格子の中の上端は `22 + 20*(r-1) - scroller.scrollTop`。これが 22 以上で、+20 が `#scroller` の `clientHeight` 以下なら見えている。文は `#notice-text`、ボタンは `#notice-go`（`getByRole("button", { name: /へ移る$/ })` か「一覧を開く」）、閉じるは `getByRole("button", { name: "知らせを閉じる" })`。

- 残る: 知らせは、移るか閉じるまで残る。知らせ（`#notice`）は帯（`#band`）の外にあり、格子の下の左に浮く（帯と格子の上の端を覆わない）。390 では画面の下の左右いっぱいで、パネルを開いていればパネルの上端の上、断り（`#status`）を出している間は隠れ、断りを閉じると戻る。1280 と 390 で、知らせの前、出た後、閉じた後の `#band` の `offsetHeight`、`#scroller` の rect の top、`scrollTop` が同じ。最下の見えている行（1280 で 34 行目、390 で 32 行目）を選んでいても `scrollTop` は動かない。知らせを出したまま、知らせの rect と一部でも重なる行（`#notice` の rect の top と bottom から、上の式で行を引く）に `xcel set` で書くと、光るだけでなく知らせが積もる（「Claude が2回変えた」）。知らせのすぐ上の行に書くと積もらない。390 で断り（`#status`）を出している間は、断りの rect と重なる行で同じになる。`#notice-go` と閉じるボタンの rect の中心で `document.elementFromPoint` がそのボタンを返す（押せる）。断り（`#status`）と同時に出したとき、1280 では 2 つの rect が重ならず、一覧を開いていても知らせの rect の right がパネルの left より左
- 文: 今のシートなら「Claude が A300 に書いた」と「A300 へ移る」。T のタブを押すと「Claude が S!A300 に書いた」に変わる。`xcel delete-rows book.xlsx --sheet S 250` は「Claude が 250行目から1行を削除した」と「250行目へ移る」、`delete-cols … Z` は「Z列へ移る」。`delete-rows … 250 2` は「250行目から2行を削除した」。`xcel row-height book.xlsx --sheet S 400:402 25` は「Claude が 400〜402行目の大きさを変えた」（「行目」の後に空白が無い）と「400行目へ移る」。一覧の行の場所は `S!250行目`、`S!250〜251行目`、`S!Z列`。大きさの変更は一覧に出ない
- まとめる: 閉じずに見えていない所へ 2 回書くと「Claude が2回変えた」と「一覧を開く」。見えている所に書いた回は数えない（2 つめを A20 にすると 1 件のまま）
- 移る: T で「A300 へ移る」を押すと、S が開き `#addr` が A300 になり、その行が縦の中央に来る（行の上端が `(clientHeight - 22) / 2 + 22` の ±20px）。知らせは消える
- 移るボタンの見た目: `#notice-go` の高さは `--control-hit-size`（44px）、背景は透明で下線付き、文字の色は札（`--popover-foreground`）と同じ
- 一覧: 「一覧を開く」か帯の `#agent-toggle`（⌘⌥A。`aria-label` が「エージェントの変更 N件」）で `#agent-changes` が開く。件数は event の `agent_writes` で決まり、閉じている間は `/api/agent-changes` を読まない（`performance.getEntriesByType('resource')` に出ない）。行は 1 回の書き込みごとの `.agent-row`（`[data-act=row][data-i]`。1 セルなら `S!A300` と「空 → y1」、表示の形式のあるセルは前と後をその形式で（`2026/12/5` を打つと書式 14 が付くので「空 → 12/5/2026」で、シリアル値でない）、3,000 セルの set なら `S!C10:E1009` と「3,000 セル」。行の削除は `S!250行目`。帯の知らせのボタンも「250行目へ移る」）で、新しい書き込みが上。`.agent-expand` で開くと `.agent-cell`（`[data-act=cell][data-j]`）が 200 件までと「ほか N セル」。行かセルを押すとそこへ移る。1280 ではパネルが開いたまま、390 ではパネルが閉じて、移った先のセルが見える。見出し（`getByRole("heading", { name: "エージェントの変更" })`）に focus を置いて Esc で閉じ、focus は `editor` に戻る。「一覧を空にする」は確認を挟まずに `POST /api/agent-changes/clear`。サーバーを kill してから押すと、行は残り、`#status` に「エージェントの変更の一覧を空にできなかった。…」が出る
- 一覧から戻す: `xcel set … --sheet S A300 y1` → 一覧の行の「元に戻す」（`.agent-revert`）を押す → A300 が前の中身に戻り、行が消え、`xcel changes` に A300 が人の変更（before は `y1`）として入る。`xcel set … --sheet S --cells '{"A300":"y1","A301":"z1"}'` の後に別の `xcel set … A300 y2` を打つと、A300 の記録は後の書き込みへ移り、一覧は `S!A300`（x → y2）と `S!A301` の 2 行に分かれる（人が画面で A300 を書いても、A300 は一覧から抜ける）。ほかで変わったセルを断るのを見るには、一覧を古いままにする。「コメントのパネル」の fetch を包む init script に `window.__delay` の口を足して `reload` し、一覧を開いて `S!A300:A301` の行が出た後に `window.__delay = "/api/agent-changes"` を置いてから `xcel set … A300 y2` を打ち、その行の「元に戻す」（`getByRole("button", { name: "S!A300:A301 を Claude が書く前に戻す" })`）を押す → A301 は前の中身に戻り、A300 は y2 のまま、`#status` に「ほかで変わったので、変えなかったセル: A300（今は y2）」。値だけを書いた `xcel set` の行にだけ「元に戻す」が出る。`xcel move`、`xcel sort`、表示の形式が付く `xcel set … A305 2026/12/5`（`xcel changes` の `styled` が true）、表に列を足した見出しの行には出ない（`GET /api/agent-changes` の `op` と `styled` で見る）。`styled` が true になる日付の set は、styles.xml のあるブック（`make_style_book.py` の `styled.xlsx` など）で打つ。styles.xml の無い最小のブックでは数のまま入り、`styled` は false で「元に戻す」が出る。表の見出しのセルを `xcel set` で書いた行は、その列名を参照する式が無ければ `op` が `set` で「元に戻す」が出て、押すと列の名前も戻る。出ないのは、綴りの変わった式（`op` が `rename`）を同じ版に含む行だけで、確かめるには見出しを参照する式（`=SUM(Sales[b])`）を置いたブックで、参照される列の見出しを書く。戻す歩の無い状態で ⌘Z を押すと、`#status` に一覧から戻せるという文が出る
- 断りとパネル: 一覧かコメントのパネル（`[aria-controls=comments]`）を開いたまま、ファイルを `chmod 444` か、フォルダを `chmod 555` にして保存のボタンを押す。`#status` と、閉じるボタン（`getByRole("button", { name: "エージェントの変更を閉じる" })`、「コメントを閉じる」）の `getBoundingClientRect` が重ならず、閉じるボタンを押せる。1280 では `#status` が帯の下の右、パネルが開いていればパネルの左に寄る。390（639 以下）では `#status` は `position: fixed` で、パネルを閉じていれば画面の下、開いていれば下から出るシートの上端の上に出る（`#status` の rect の bottom がパネルの top より上。`#status` は `#band` の外にあり、z-index 5 で下から出るシート（4）より上）。`resize 390 800` と `resize 390 480` で、`#status-text` の rect の中を縦 8px ごとに左、中、右の 3 点で `document.elementFromPoint` を引き、どの点も `#status` の中の要素か（パネルに隠れていないか）、`#status-close` の rect が `0 ≤ top` と `right ≤ innerWidth` に収まるかを見る。補助の流れは無いので、`page.evaluate` で書く。`position: fixed` の要素は `offsetParent` が null なので、見えているかは `hidden` と `elementFromPoint` で見る。終わったら mode を戻す
- 吹き出しを閉じる: `#status` は `#status-text`（role=alert）と × の `getByRole("button", { name: "断りを閉じる" })` を持つ。× で操作の断り（保存の失敗など）が消え、`#status` が `hidden` になり、`document.activeElement.id` が `editor` になる。サーバーを kill した後の「サーバーとつながっていない…」は、× を押しても残る（同時に出ていた操作の断りだけが消える）。× の `getBoundingClientRect` の右端が吹き出しの右端と `innerWidth` の内にあるかも見る
- パネルの置き場: コメントのパネル（`#comments`）とエージェントの変更（`#agent-changes`）は同じ置き場で、開くのは 1 つだけ。開く前に `page.evaluate` で `MutationObserver`（`attributeFilter: ["hidden", "class"]`、`subtree: true`）を body に張り、`!comments.hidden && !agent.hidden` か、body の class に `comments-open` と `agent-open` が同時にある瞬間に `window.__both = true` を立てる。コメントを開いたまま「一覧を開く」、一覧を開いたまま `#comments-toggle`、一覧を開いたままコメントのあるセルを押して `#cell-comment` の順に押し、最後に `window.__both` が false。コメントは `POST /api/comments`（`{"sheet":"S","range":"A5","text":"…"}`）で付ける
- 知らせのたびに見る場所は、選んだ打つ先、`scrollTop`、`#band` の `offsetHeight`。playwright の `run-code` の返事は 1 行の JSON 文字列にして返し、`rg '^"'` で拾う

### 打っている間の衝突（画面）

人がセルを打っている間に、ほかの書き手が同じセルを書くと、数式バーの右の端に札（`#clash`、role=status）が重なる（`#google-src` と同じ置き方。長い文は切り、全部は `title`）。上と同じブックで S の B3 を選び、`x` を打つ（Enter は押さない）。

- 札: 打っている間に `XCEL_PORT=<port> xcel set book.xlsx --sheet S B3 y` → `#clash` が見え、文が「Claude がこのセルを y にした。Esc で y を残す、Enter で上書き」（16 文字より長い中身は 15 文字と「…」に切る）。`#clash` の `title` は中身を切らない全文で、札を隠すと空になる。`#band` の `offsetHeight`、`#scroller` の rect の top、`#input` の rect の幅は札の前と同じ。札の rect は `#input` の rect の中の右に収まる。数式バーの左に線は出ない（`#input` の `box-shadow` が none）
- 上書き: 札が出た後に打っている文を変える（`a` か Backspace）→ Enter で B3 が `xa`（Backspace なら空）、`#clash` が隠れる。文を変えないキー（Shift、⌘、F2 で始めた編集の中で caret を動かす ←、→）だけでは打ったことにならず、Enter は断られる。IME の確定は、CDP（`page.context().newCDPSession(page)`）で `Input.imeSetComposition {text:'か',selectionStart:1,selectionEnd:1}` を `xcel set` の前に送り、札が出た後に `Input.insertText {text:'か'}` で確定してから Enter → 断られる（本物の変換ではない）。`=A1+` と打った後の札なら、矢印での参照の差し込みと F4 の `$` は文を変えるので上書きになる。IME の確定だけ（日本語の入力で、札が出る前から変換していた文を Enter で確定）でも断られる
- 断る: 札が出た後に文を変えずに Enter（`xcel set` の直後）→ B3 は `y` のまま（`xcel read`）、`#status` は出ず（断りは札だけ）、編集は B3 で `x` のまま続き、札の文は同じ。もう一度 Enter で B3 が `x`。確定の後にほかのセルで打ち始めていて B3 の編集に戻れなかったときだけ、`#status` に「ほかで変わったので、変えなかったセル: B3（今は y）」が出る
- 届かない場合: 打っている間に別のセル（B4）へ `xcel set` → 札は出ず、Enter で B3 に書ける。自分の画面の書き込み（ほかのタブでなく、この画面）では札は出ない
- Esc で編集をやめると `#clash` が隠れ、`#input` が今の中身（`y`）になる。続けて F2 で始めた中身も `y`
- 帯の知らせ（`#notice`）を出したまま札を出しても、知らせは隠れず、2 つの rect は重ならない
- 入力規則のセル: `POST /api/validations` に `{"sheet":"S","rule":{"ranges":["D3"],"type":"list","source":"\"a,b\"","allow_blank":true,"show_dropdown":true,"error_style":"stop","show_prompt":false,"show_error":true}}` を送り、D3 で `xz` を打つ間に `xcel set … D3 a` → Enter で `#rule-dialog` が開く（ボタンは「再試行」「キャンセル」。`page.locator("#rule-dialog").getByRole("button", { name: "再試行" })`）。「再試行」で D3 の編集に戻り、`#clash` が戻る。`b` を打って Enter → D3 が `b`（再試行の後に文を変えたので上書き）

## 入力規則と条件付き書式の規則

- 見本のブック（`@testbook.sample()`）をファイルにするには、スクラッチの写しに `cmd/mkbook` を足す。`moon.pkg` は `moonbitlang/async/fs`、`moonbitlang/core/env`、`pomesaka/xcel/src/testbook` を import し、`supported_targets = "-all+native"` と `pkgtype(kind: "executable")` にする。`main` で `@fs.create(@env.args()[1], allow_existing=true)` に `@testbook.sample()` を書き、`mkbook.exe <スクラッチ>/work/sample.xlsx` を打つ。リポジトリには足さない
- サーバーで規則を読む GET の口は、1 セルに掛かる入力規則を返す `GET /api/cell` の `validation` だけ。書いた後の状態は、返事の `rule`、`/api/cells` の塗り、`xcel save` の後の `xcel validations` と `xcel cf --rules` で見る
- `cf --rules` の規則をそのまま `set-cf --priority P` で送り返すと通り、version が上がらない
- `dxf` を残したまま `format` を変えると 400、`dxf: null` にすると通る。ファイルから読んだ dxf と同じ中身の `format` を足すと新しい dxf になり、2 回目からはそれを使い回す。dxf の数は `unzip -p <ブック> xl/styles.xml | grep -o '<dxfs count="[0-9]*"'` で見る

## セルの挿入と削除を HTTP と CLI で確かめる

セルの挿入と削除、行と列の挿入と削除の undo、式の参照のずらし、条件付き書式と入力規則の範囲の分け方を変えたときに使う。画面は通さず、実際のブックの複製を開いた release の xcel-serve に HTTP と CLI から当て、前後の読み、undo、保存と開き直し、calc-compare、XSD の検査で確かめる。

コマンドはリポジトリの直下で、1 つずつ打つ。補助のスクリプトは `.claude/skills/verify/cells/` にあり、作業のフォルダ（`XCEL_VERIFY_DIR`、既定 `~/.claude/tmp/xcel-cells-verify`）の決まった名前のファイル（`port`、`pid`、`version`、`book.xlsx`）で次のコマンドに値を渡すので、シェルの変数を持ち越さなくてよい。

能力の確かめのブック（`XCEL_CAPABILITY_XLSX`）は取引先の資料なので、スクリプトはセルの値とシート名を出さず、番地、件数、状態コードだけを出す。断る返事の `error` の文にはシート名が入るので、報告に写さない。

### 起動

```sh
.claude/skills/verify/cells/prepare.sh            # 作業コピーを写して release でビルドし、ブックを複製し、空きポートを選ぶ。省けば $XCEL_CAPABILITY_XLSX
.claude/skills/verify/cells/start.sh              # 複製を開く。「started pid=… port=…」が出れば使える
```

- `prepare.sh` は作業コピーを `$XCEL_VERIFY_DIR/snap` に写してからビルドする。ほかのセッションが同じ作業コピーで `moon build` しても、確かめているバイナリが入れ替わらない。写した版は `$XCEL_VERIFY_DIR/version` にある
- `start.sh` はログ（`serve.log`）の `open_ms` の行を待ち、ポートの持ち主が控えた PID かを確かめる

### 状態の確認

```sh
.claude/skills/verify/cells/status.sh
```

`OK pid=… port=… snap_version=…` が出れば操作してよい。PID が動いていない、ポートの持ち主が違う、開いているブックが `book.xlsx` でないときは `NG: …` で終わる。

### 操作

```sh
python3 -I .claude/skills/verify/cells/cells_flow.py     # down、right、up、left を HTTP と CLI で当て、前後を比べ、undo を送る
python3 -I .claude/skills/verify/cells/break_flow.py     # 間違えた本文、同時の 2 つ、書き込みやずれる編集を挟んだ undo、SSE
python3 -I .claude/skills/verify/cells/break_flow2.py    # 端の外への押し出し、古い base
python3 -I .claude/skills/verify/cells/formula_diff.py 0 H400:I401 left 8   # 1 つの操作で書き換わった式を前後で並べ、undo で戻す
```

- `cells_flow.py` は各ケースで、ブック全部のセルを `xcel read` で読み、操作し、読み直す。帯の中（`down` と `up` は範囲の列、`right` と `left` は範囲の行）のセルは期待どおりにずれたか、帯の外は同じ所にあるかを、型と値で比べる。式の値の違いは `band_bad` と `out_bad` に番地と `formula` で出る。帯を一部だけ含む範囲（`$G100:$J100` など）は変えない決まりなので、その式の値が変わるのは正しい。`formula_diff.py` で式の書き換えを見て、決まりどおりかを確かめる
- その後に返事の `undo` を逆の口（挿入なら `/api/rows/delete` か `/api/cols/delete`、削除なら `/api/rows/insert` か `/api/cols/insert`）へ送り、全部のセルと結合が前と同じか（`undo_restored`）、同じ `undo` の 2 回めが 409 か（`undo_again_status`）を見る。結果は `$XCEL_VERIFY_DIR/cells_flow.out.json` にも書く
- ケース（範囲と入口）は `cells_flow.py` の `CASES` にある。能力の確かめのブックの並び（最初のシートの B〜F 列と Q 列に式、結合が B3:E4 など、2 つめと 3 つめのシートにオートフィルター）に合わせてあるので、別のブックでは `xcel sheets` と `xcel read` の件数を見て選び直す
- HTTP は `x-xcel-token`（`~/.cache/xcel/token`）と `host: 127.0.0.1:<port>` の見出しが要る。CLI は `XCEL_PORT=<port>` を付けると、そのサーバーを通す（`xc.py` の `cli` と `http`）
- `xcel read` に `XCEL_PORT=<port>` を付けると、ファイルでなくサーバーの今の値（保存していない書き込みも）を読む。元に戻すの確かめは、保存せずにこの読みを前後で比べてよい
- `xcel set` の元に戻すは、返事に `undo` が無い。画面の`@view.revert_body`と同じに組んで送る。返事の `written` の各項目から `{"at": at, before の欄（value、formula、error のどれか）, "expect": after}` を作り、`style_before` と `style_after` が両方あれば `"style": style_before, "style_expect": style_after`、`before_kind` があれば `"kind": before_kind` を足す。本文は `{"sheet": 返事の sheet, "cells": [...], "undoes": 返事の version}` で、`x-xcel-client` を付けて `POST /api/set` へ送る

### 証拠

```sh
python3 -I .claude/skills/verify/cells/save_flow.py     # 8 つの操作を当てて xcel save、サーバーを起動し直し、セル、結合、規則、条件付き書式の塗りが同じかを見る
.claude/skills/verify/cells/compare-saved.sh            # 保存したブックの calc-compare と XSD の検査
```

- `save_flow.py` は保存したブックを `$XCEL_VERIFY_DIR/saved.xlsx` に写し、サーバーを起動し直す（PID は `pid` に書き直す）。`cells_and_merged_same True` と、シートごとの `validations_same`、`cf_rules_same`、`cf_eval_same` が全部 True であること
- `compare-saved.sh` は `calc-compare` の「食い違い: 0」と、`scripts/xlsx-validate.py --baseline orig.xlsx saved.xlsx` の `errors` が 0 かを出す。`scripts/save-validate.sh --book <ブック>` は渡したブックをさらに編集し、渡したブックを基準（`--baseline`）にして比べるので、保存したブックが元から持つ誤りは数えない。セルの挿入と削除で入った誤りを見るのは `compare-saved.sh` のほう
- `cells_flow.py` の後に打ってもよい。`right` の挿入を undo で戻した後も、条件付き書式と入力規則の範囲は分かれたまま残る（覆うセルと評価した塗りは前と同じ）ので、そのときの保存では `sqref` が長くなる。分かれ方は `unzip -p "$XCEL_VERIFY_DIR/saved.xlsx" xl/worksheets/sheet1.xml | rg -o 'sqref="[^"]*"'` で見る
- 確かめた版は `$XCEL_VERIFY_DIR/version`

### 片付け

```sh
.claude/skills/verify/cells/stop.sh
```

`start.sh` が控えた PID だけを止める。`orig.xlsx`、`saved.xlsx`、`cells_flow.out.json`、`serve.log` は `$XCEL_VERIFY_DIR` に残る。取引先のブックの複製なので、報告を書き終えたら `$XCEL_VERIFY_DIR` の `*.xlsx` を消す。

## 行の編集の保存で、開いたときの結合とオートフィルターを確かめる

結合とオートフィルターを持つシートで、範囲の移動、結合の解除、フィルターの付け外しと、行の編集やセルの挿入を混ぜた保存を変えたときに使う。保存は、記録した行の編集を開いたときの部品に当て直して書くので、今のモデルにだけ当てて通っても、保存で断ることがある。合成のブックをサーバーで開き、CLI から当てて保存し、読み直しと部品の文字で確かめる。

- ある版の木を、ワークスペースの作業コピーを動かさずに写すには `jj file list -r <rev> --ignore-working-copy` と `jj file show -r <rev> --ignore-working-copy -- 'root-file:"<path>"'` を使う。写した木で release でビルドすれば、直す前の版（main）と直した版を並べて動かせる
- ブックは `python3 -I .claude/skills/verify/make_replay_book.py <フォルダ>` で作る（`merge.xlsx`、`filter.xlsx`、`both.xlsx`、`sorted.xlsx`）。sheetData の後ろに autoFilter、mergeCells の順に置き、結合の左上でないセルには値を書かない（値があると結合を断る）
- サーバーを `XCEL_PORT=<port> xcel-serve <ブックの複製>` で起動し、CLI に同じ `XCEL_PORT` を付けて打つ。道ごとに次を打ち、最後に `xcel save <ブック>` が断らず、`xcel read` の `merged` と `xcel table` の `filter` が今のモデルと同じかを見る
  - 範囲の移動で動かした結合: `xcel move <ブック> --sheet S B3:C4 E10`、続けて `xcel insert-cells <ブック> --sheet S B4 --shift down`
  - 解いた結合: `xcel unmerge <ブック> --sheet S B3:C4`、続けて同じ insert-cells
  - 外したオートフィルター: `xcel filter <ブック> --sheet S --clear`、続けて同じ insert-cells
  - 外した、sortState のあるオートフィルター（`sorted.xlsx`）: `xcel filter <ブック> --sheet S --clear`、続けて範囲を割らずに動かす `xcel insert-rows <ブック> --sheet S 1`
  - 触っていない、sortState のあるオートフィルター（`sorted.xlsx`）: `xcel insert-rows <ブック> --sheet S 1` だけ。保存が通り、`<sortState ref="A3:D10">` と `<sortCondition ref="A3:A10"/>` に 1 行ずれる
  - 条件だけを変えたオートフィルター（`filter.xlsx`）: `xcel filter <ブック> --sheet S '{"range":"A1:D9","columns":[{"col":"C","custom":{"all":false,"conds":[{"op":"greaterThanOrEqual","value":"50"}]}}]}'`、続けて `xcel insert-rows <ブック> --sheet S 1`
- 並べ替えの状態の道は `python3 -I .claude/skills/verify/make_sort_books.py <フォルダ>` のブックで確かめる（`sorted2.xlsx` は条件が 2 つ、`wide.xlsx` はフィルターより広い sortState、`table.xlsx` は表の直下、`table2.xlsx` は表の autoFilter の中）。表のブックは tableParts、シートの rels、`[Content_Types].xml` の table の Override をそろえ、tableColumn の name を見出しのセルの文字と同じにする。表の道は `unzip -p <ブック> xl/tables/table1.xml` も見る
- 条件が 2 つのブック（`sorted2.xlsx`）に `xcel delete-cols <ブック> --sheet S A` を打って保存し、A の条件だけが消えて C の条件が B にずれて残るかを見る
- 保存した部品が XML として読めるかを `unzip -p <ブック> xl/worksheets/sheet1.xml | python3 -I -c 'import sys,xml.dom.minidom as m; m.parseString(sys.stdin.buffer.read()); print("ok")'` で見る。`xcel save` が exit 0 でも、壊れた部品を書いていたことがある（読み直す `xcel read` も開けない）
- 掛からない編集で元の文字が残るか: `both.xlsx` に、結合にもフィルターにも掛からない `xcel set` か `insert-cells --sheet S K5 --shift down` だけを当てて保存し、`unzip -p <ブック> xl/worksheets/sheet1.xml | rg -o '<mergeCells.*?</mergeCells>|<autoFilter[^>]*/>|<autoFilter.*?</autoFilter>'` で取り出した文字を、元のブックから同じに取り出したものと `cmp` する
- サーバーは起動したときに控えた PID だけを止める

## 画面の口の URL と SSE を 2 つの版で比べる

画面が送る URL（シート名と探す文字の逃がし方）、SSE の event ごとの画面の動き、コピーの点線の消え方を、直した版と `main` で同じ操作をして比べる。playwright-cli を使わず、Node の playwright で 1 本の流れとして流す。

### 起動

```sh
mise exec -- which moon        # リポジトリの中で打ち、出たフォルダを PATH の先頭に足して、写した木ごとに次の 2 つ
moon build --target js --release
moon build --target native --release
python3 -I .claude/skills/verify/make_special_book.py <スクラッチ>/work-<版>
```

- 版ごとの木は `jj file list --ignore-working-copy -r <rev>` と `jj file show --ignore-working-copy -r <rev> -- 'root-file:"<path>"'` で空のフォルダへ写し、`jj log --ignore-working-copy -r <rev> --no-graph -T commit_id > <写した先>/.exported-commit` で版を控える
- `make_special_book.py` は `special.xlsx`（シート `A&B`、`売上 2024`、`q#%+`、`it's (1)!`、`😀 絵`、`Plain`。各シートの A1:A3 に `i*100+1..3`、B2 に `apple<i>`、A150 と AH1 に 2 つ目の塊の値、最小の styles.xml）と複製を作る。Excel は `\ / ? * [ ] :` をシート名に許さないので、`/` はシート名でなく探す文字で試す
- サーバーは版ごとに別のポートで、ブックのフォルダから起こす: `(cd <スクラッチ>/work-<版> && exec env XCEL_PORT=<port> XCEL_WEB_JS=<スクラッチ>/<版>/_build/js/release/build/web/web.js <スクラッチ>/<版>/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe special.xlsx) > <スクラッチ>/serve-<版>.log 2>&1 &` と `echo $!`。ログの 1 行目はトークン入りの URL なので `cat` しない
- playwright-cli の同梱の playwright は、入っていない版の chromium（`chromium_headless_shell-1212`）を探して起動できない。流れは `~/Library/Caches/ms-playwright/chromium_headless_shell-<版>/.../chrome-headless-shell` の一番新しい版を `executablePath` に渡す（`XCEL_VERIFY_CHROME` で変えられる）。playwright は `npm root -g` の下の `@playwright/cli/node_modules/playwright` を読み、`XCEL_VERIFY_PLAYWRIGHT` で変えられる

### 状態の確認

```sh
lsof -t -nP -iTCP:<port> -sTCP:LISTEN     # 起動したときの $! と同じ
cat <スクラッチ>/<版>/.exported-commit      # 写した版（写すときに jj log -T commit_id で書いておく）
```

### 操作

```sh
node .claude/skills/verify/route/route_sse_flow.js <版の名前> <port> <スクラッチ>/work-<版> <スクラッチ>/<版>/_build/native/release/build/cmd/xcel/xcel.exe <スクラッチ>/out-<版> <起動したときに控えた PID>
```

- A: シートごとにタブ（`getByRole("tab", { name, exact: true })`）を押し、A1 を選んで `#input`、縦と横にスクロールして 2 つ目の塊、D1 に打つ、行の見出しの右クリックで `#line-menu [data-act=insert]` と `delete`、`q#%+` のタブの dblclick で `q#%+ r&n` に名前を変えて E1 に打つ、⌘F で `apple` と `w1&#+`、Ctrl+H で置換、`/api/set` で B5 に `x/y?z% #` を書いて `x/y?z%` と `/` を探す。書けたかは Node から `GET /api/cell?name=<encodeURIComponent したシート名>&at=…` の `input` で見る
- B: `売上 2024` を開いたまま `xcel set`（見えている B1、見えていない A300）、`insert-rows`、`move`、`sort`、`POST /api/comments` と `xcel reply`、`xcel save` を打ち、`#notice-text`、`#agent-toggle` の `aria-label`、`#save .label`、`document.title`、`#comments-toggle`、その後に取り直した GET の数を記録する。同じ流れが Node で `/api/events` を聞き、event の名前と data も記録する
- C: B6:C7 を ⌘C して F12 を押し、`#grid` の 6 行目の上の辺（`#scroller` の top + 22 + 100 から 9 画素の帯、B から C の幅）を、コピーの前と画素で比べる。点線があれば 160、無ければ 0。`xcel set`、`format`、別シートの `set`、`merge`、`col-width`、`hide-rows` では残り、`insert-rows`、`move`、`sort`、`add-sheet` で 0
- D: 流れが `page.on("request")` で画面の要求を全部（トークンは `<TOKEN>` に伏せて）`result.json` の `requests` に書く

### 証拠

```sh
jq -c '.steps[]' <スクラッチ>/out-<版>/result.json > <スクラッチ>/steps-<版>.txt     # 2 つの版を diff する
jq -r '.requests[]' <スクラッチ>/out-<版>/result.json | sed -E 's/"client":"[^"]*"//' | sort > <スクラッチ>/req-<版>.sorted
diff <スクラッチ>/req-main.sorted <スクラッチ>/req-<直した版>.sorted | rg '^[<>]' | sed -E 's/&(r|c|at)=[^&]*//g' | sort | uniq -c
jq -r '.console[]' <スクラッチ>/out-<版>/result.json | rg -v willReadFrequently        # 空なら画面のエラーは無い
```

- 要求の並びは塊の返事の順で前後するので、並べ替えてから比べる。`client` は画面ごとの乱数なので消す
- 画像は `<スクラッチ>/out-<版>/*.png`（A-1..5、A-rename、A-replace、A-find-slash、B-*、C-copied）

### 画面の操作を 2 つの版に当てて、観察を比べる（compare/）

大きな作り直しの後に、意図した変更のほかに振る舞いが変わっていないかを見る。`compare/` の流れ（`f0_api.js`〜`f9_undo.js`）は、版ごとに同じ画面の操作と API と CLI を当て、観察を `obs.json` に書く。各流れの 2 行目に、確かめることと開くブックがある（「項目 1」などの番号は、流れを作ったときの確かめの依頼の番号）。

- 置き場（`XCEL_COMPARE_DIR`）の下に、「画面の口の URL と SSE を 2 つの版で比べる」の「起動」と同じに `jj file show` で写して release でビルドした木 `new/` と `base/`、ブックのフォルダ `bk-new/` と `bk-base/` を置く。ブックは `make_*_book.py` で作る（`sort.xlsx`、`link.xlsx`、`valid.xlsx`、`styled.xlsx`、`filter.xlsx`、`nav.xlsx`、`placed.xlsx`、`find.xlsx`、`sheets.xlsx`、`move.xlsx`、コメントは `make_comment_book.py` の `cb.xlsx`、`bad.xlsx` は `compare/make_bad_book.py`）。流れはブックを書き換えるので、流し直す前に作り直すか `.orig.xlsx` を写し直す
- サーバーは `compare/serve.sh` が `HOME=<置き場>/home-<版>` で起こす。トークンが版ごとに分かれ、手元の `~/.cache/xcel/token` に触らない。流れは `<置き場>/home-<版>/.cache/xcel/token` を読み、CLI にも同じ `HOME` を渡す。ログの 1 行目のトークンは、サーバーを止める所で `compare/mask_log.sh` が伏せる
- `HOME` を版ごとのフォルダにして `mise exec` を通すと「mise.toml が信頼されていない」で止まる。node は `mise exec` を通さずに呼ぶ（`NODE` で渡せる）。node@lts の `npm root -g` の下に `@playwright/cli` が無いときは、`XCEL_VERIFY_PLAYWRIGHT` に playwright のフォルダを渡す（`browser_paths.js`）
- 1 本を両方の版で流して diff: `XCEL_COMPARE_DIR=<置き場> .claude/skills/verify/compare/run.sh <流れ>.js <ブック> <new のポート> <base のポート>`。観察は `<置き場>/out/<流れ>-<版>/obs.json`、違いが無ければ `NO DIFF`。どちらかの `obs.json` が無いか `FLOW_ERROR` で止まっていれば、比べずに 1 で終わる
- 行の編集の保存の道（上の「行の編集の保存で…」）は `compare/replay.sh <版> <ポート>`、実際のブックは `XCEL_CAPABILITY_XLSX=<ブック> python3 -I compare/cap.py <版> <ポート> <keep|undo>`（件数と状態コードだけを出す）
- `scripts/save-validate.sh` を写した木で流すときは、`chmod +x scripts/*.sh scripts/*.py`（`jj file show` は実行の印を写さない）と、`XCEL_ECMA_XSD_DIR=$HOME/.cache/xcel/ecma-376`、`MOON_HOME=$HOME/.moon` を付けてから `HOME` を分ける（HOME を変えると XSD とツールの置き場を見失う）

### 片付け

流れに PID（正の整数だけ。ほかは止めずに断る）を渡していれば、流れが成功しても失敗しても終わりに止める。渡さなかったか、流れを途中で止めた（Ctrl+C、kill）ときは手で止める。

```sh
kill <起動したときに控えた PID>
```

## 図（xcel drawing と sheets の drawing）を CLI とサーバーで確かめる

`xcel drawing`、`xcel sheets`の`drawing`、図の部品の読み方（`src/xlsx/drawing_read.mbt`、`src/drawing`、`src/view/drawing.mbt`）を変えたときに使う。画面は通さない。ブックは`make_book.py`が作る作り物で、期待値は`expected.ts`に XML から手で計算して書いてある。

コマンドはリポジトリの直下で、1 つずつ打つ。値は作業のフォルダ（`XCEL_VERIFY_DIR`、既定`~/.claude/tmp/xcel-drawing-verify`）の決まった名前のファイル（`port`、`version`、`work/srv.pid`）で渡すので、シェルの変数を持ち越さなくてよい。xcel と xcel-serve は`HOME`を作業のフォルダの`home/`にして動かすので、実際の`~/.cache/xcel`のトークンとサーバーの記録に触れない。

### 起動

```sh
.claude/skills/verify/drawing/prepare.sh          # 作業コピーを写して release でビルドし、work/ にブックを作り、空きポートを選ぶ。「prepared …」
bun .claude/skills/verify/drawing/file_flow.ts    # サーバーを起動する前に流す（ファイルを読む答え）。最後の行が ALL PASS
bun .claude/skills/verify/drawing/graph_flow.ts   # 同じく、--as graph のファイルを読む答え（graph.xlsx）
bun .claude/skills/verify/drawing/marker_flow.ts file "$HOME/.claude/tmp/xcel-drawing-verify/work/file.json"   # 同じく、--as graph の marker（marker.xlsx）。XCEL_VERIFY_DIR を変えたらその下に
.claude/skills/verify/drawing/start.sh            # work/noalt.xlsx の複製 srv.xlsx を開く。「started pid=… port=…」が出れば使える
```

- `work/drawing.xlsx`: シート Draw（四角と文字とテーマの塗り、図形を結んだ矢印のつなぎ線、結んでいない反転した線、90 度回したつなぎ線、0.5 倍のグループの中に 10000 倍のグループ、回したグループ、`mc:AlternateContent`、画像、画像で塗った図形、グラフ、テーマの塗りの型 3 番）、Empty（図の部品なし）、Pics（Draw と同じ image1.png の画像）、Blank（図の無い空の部品）。どの図も使わない`xl/media/image3.png`を持つ
- `work/noalt.xlsx`は`mc:AlternateContent`の図を抜いた同じブック。行と列の挿入と削除は、`mc:AlternateContent`の中の図があると「a drawing in mc:AlternateContent cannot be moved」で断り、高さ 0 の図（つなぎ線 D3→F3）の行の上への挿入は「a drawing of zero size cannot be moved by this edit」で断る（どちらも保存の決まり）。アンカーの動きはこのブックで確かめる
- `work/broken.xlsx`は Draw の図の部品の XML を途中で切ったもの
- `work/graph.xlsx`（`make_graph_book.py`）: シート Net は構成図。枠の四角「VPC」の中にアイコンの画像（`図 43`など、descr は空）とすぐ下の文字（Web、DB。DB は画像と倍率 1 のグループの中）、結んでいない 3 本の折れ線（継ぎ目を 0.5 pt ずらし、最後の線分の tailEnd だけに矢じり）、枠の辺の上で終わる線、T 字の分かれ、stCxn で結んだ線、文字の無い四角。Plain は文字の四角 1 つ、Empty は図の部品なし。`--as graph`の期待値は`graph_expected.ts`に XML の pt から手で計算して書いてある
- `work/marker.xlsx`（`make_marker_book.py`。`make_graph_book.py`の部品の関数を借りる）: シート Net に、画像と文字の無い四角のまわりの番号の図形（`1`、`(3)`、`①`など）と名前の図形、それらに結んだ線と結んでいない線、`marker`の形の表の図形を置く。`marker_flow.ts`は、`marker`の値、距離順の並び、`marker`でない候補を 3 つまで数える上限を確かめ、答えを JSON に書く。ファイルの答え（`file`）とサーバーの答え（`start.sh marker.xlsx`の後に`server`）を書いて`diff`する
- 右下のアンカー（`to`）は、挿入の境に接していれば動かない。`S1→U5`の画像は 5 行目の前に足しても`to`が`U5`のまま

### 状態の確認

```sh
.claude/skills/verify/drawing/status.sh
```

`OK pid=… port=… snap_version=…`が出れば操作してよい。PID が動いていない、ポートの持ち主が違う、`GET /api/book`が 200 でないときは`NG: …`。

### 操作

```sh
bun .claude/skills/verify/drawing/server_flow.ts          # サーバー越しの drawing と sheets、CLI の insert-rows、HTTP の列の挿入とシートの名前の変更と追加の後の答え、--out
.claude/skills/verify/drawing/stop.sh
.claude/skills/verify/drawing/start.sh
bun .claude/skills/verify/drawing/break_flow.ts           # 挿入の undo、図の行の削除、別のフォルダからの絶対パス、保存して止めた後のファイルの答え。最後にサーバーを止める
.claude/skills/verify/drawing/start.sh broken.xlsx
bun .claude/skills/verify/drawing/broken_server_flow.ts   # 図の部品が読めないブックを開いたサーバー
.claude/skills/verify/drawing/stop.sh
.claude/skills/verify/drawing/start.sh graph.xlsx
bun .claude/skills/verify/drawing/graph_server_flow.ts    # --as graph をサーバー越しに。行の挿入とシートの名前の変更の後、--out
.claude/skills/verify/drawing/stop.sh
.claude/skills/verify/drawing/start.sh marker.xlsx
bun .claude/skills/verify/drawing/marker_flow.ts server "$HOME/.claude/tmp/xcel-drawing-verify/work/server.json"   # marker をサーバー越しに。file.json と diff して差が無いこと
.claude/skills/verify/drawing/stop.sh
```

- どの流れも`PASS`と`FAIL`を 1 行ずつ出し、最後の行が`ALL PASS`か`<n> FAILED`。`FAIL`の行には`got`と`want`が JSON で付く
- `server_flow.ts`と`break_flow.ts`はサーバーの状態を変えるので、流し直すときは`stop.sh`と`start.sh`から
- 期待値の`drawObjects(rowAt, rows, colAt, cols)`は、0 から数えた行`rowAt`の前に`rows`行、列`colAt`の前に`cols`列を足した後のアンカーを返す

### 証拠

- 流れの出力（PASS と FAIL の行、断りの`stderr`）を報告に貼る。書き出した画像は`$XCEL_VERIFY_DIR/work/out1`、`out3`、`srv-out`にあり、流れが元の部品（`work/orig-image*.png`）と`cmp`で比べる
- サーバーのログは`$XCEL_VERIFY_DIR/work/serve.log`（1 行目にトークンが出るので写さない）。確かめた版は`$XCEL_VERIFY_DIR/version`

### 片付け

```sh
.claude/skills/verify/drawing/stop.sh
```

`work/srv.pid`の PID だけを止める。ブック、書き出した画像、ログは`$XCEL_VERIFY_DIR`に残る。

## xcel shot を確かめる

`xcel shot <book> [--sheet S] [--range A1:I30] [--scale 1-4] --out out.png` は、そのブックを開いた `xcel-serve` と headless の Chrome（`XCEL_CHROME`、無ければ `/Applications/Google Chrome.app/...`）で範囲の格子を PNG にする。流れの補助は `.claude/skills/verify/shot/` にある。`<木>` は release でビルドした木、`<work>` はブックのフォルダ。

- ブック: `make_style_book.py` の `styled.xlsx`（シート S）と、`python3 -I .claude/skills/verify/shot/make_shot_books.py <work>` の `over.xlsx`（S の A1:A3 に B 列より右へはみ出す長い文字、シート Two）と `big.xlsx`（1 行目に A..AZ、A 列に 5000 行。範囲を省くと大きすぎる）。固定、結合、フィルター、メモ、隠れは `make_freeze_book.py`、`make_merge_book.py`、`make_filter_book.py`（`xcel filter` で ▼ を付ける）、`make_placed_book.py`、`make_hidden_book.py`（`xcel hide-rows`、`hide-cols` で隠す）
- 起動: ブックごとに別のポートで、ブックのフォルダから `(cd <work> && exec env XCEL_PORT=<port> XCEL_WEB_JS=<木>/_build/js/release/build/web/web.js <木>/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe styled.xlsx) > <work>/serve-<port>.log 2>&1 &` を打ち、`$!` を控える。`lsof -t -nP -iTCP:<port> -sTCP:LISTEN` が同じ PID になれば使える
- 撮る: `XCEL_PORT=<port> <木>/_build/native/release/build/cmd/xcel/xcel.exe shot <work>/styled.xlsx --range B2:D9 --scale 1 --out <置き場>/b2d9.png`。標準出力の `{out, sheet, range, width, height, scale}` の width と height が `sips -g pixelWidth -g pixelHeight <png>` と同じ。styled の B2:D9 は scale 1 で 270×163、2 で 540×326（範囲の 267×160 に、端の罫線のための余白の上と左 1、右と下 2 を足す）、範囲を省くと `A1:L11` の 2142×446。1 回 0.5 秒ほど
- 画面と比べる: 同じブックを `playwright-cli -s=<セッション> open <URL>`（スクラッチのフォルダで打つ）、`resize 1100 380` で撮り、PNG を Read で並べる。塗り、罫線、結合、揃え、はみ出す文字が同じで、見出し、選択の枠、コメントとメモの印、フィルターの ▼、帯が無い。`over.xlsx` の `--range B1:D3` に A 列の文字が入る
- 端の罫線: `python3 -I .claude/skills/verify/shot/png_edge.py <png>…` は、PNG の上下左右の端の 1 画素の行と列の暗い画素を数える。余白を足したので、端の 1 画素の行と列は空で、最後の行の下と最後の列の右の罫線は端から 2 画素目に入る。styled の B2:D9 の scale 1 は `bottom-1 267`（結合 B8:D9 の下の線）、`right-1 60`（結合の右の線と D5 の太線）。余白の無い版では下と右の細線が PNG に入らなかった（2026-12-16、8066306b2a6c で確認）
- 断り: どれも終了コード 1、標準出力は空、標準エラーに `{"error"}`。無いシート（`--sheet Nope`、「シート Nope が無い」）、読めない範囲（`B2:`、`S!A1:B2`、小文字の `b2:c3` も「bad --range」）、範囲を省いた `big.xlsx`（「シートの描く範囲 A1:AZ5000 は 3328×100000 ピクセル…」）、`--scale 5`、`0`、`x`、`--out` 無し、サーバーの無いポート（「xcel-serve につながらない」）、別のブックを開いたポート（「別のブック（…）を開いている」）、`XCEL_CHROME=/nonexistent`（「実行できない」）、`XCEL_CHROME=/usr/bin/false`（「Chrome が撮る前に終わった（終了コード 1）」、0.1 秒ほど）、隠した列だけの範囲（「行か列がすべて隠れていて」）、書けない `--out`（Chrome で撮った後に「--out の … に書けない」）
- 印の口: styled.xlsx を開いたサーバーで `.claude/skills/verify/shot/ticket.sh <port>`。`POST /api/shot`（トークン）で作った印の id を `x-xcel-token` に入れ、spec、S の sheet と cells が 200、別の name と name 無しの sheet、book、cell、set、events、shot、shot/result が 401、トークンで spec と done が 401、done の後は印でどの口も 401、result は pending、error、gone の順。`OK`/`NG` の行を出し、NG があれば 1 で終わる
- ps と後片付け: `.claude/skills/verify/shot/ps.sh <木> <work> <port> <置き場>`（styled.xlsx を scale 4 で撮る）。撮っている間の `ps` に Chrome の引数（`--headless=new … --user-data-dir=~/.cache/xcel/shot-<CLI の PID> http://127.0.0.1:<port>/shot#t=<id>`）があり、トークンが無いこと、撮った後に Chrome のプロセスと `~/.cache/xcel/shot-*` が 0 であることを出す。`/Applications` の下の Chrome だけを数えるので、`XCEL_CHROME` で別の置き場を使うときは直す
- 待ちの上限と印の期限: `.claude/skills/verify/shot/expire.sh <木> <work> <port> <置き場>`（60 秒ほどかかる）。結果を返さない偽の Chrome（`fakechrome.sh`）で 31 秒後に「30 秒待っても…」と終了コード 1、偽の Chrome が止まり、shot-* が残らない。curl で作った印は 31 秒では 200、62 秒では 401
- 画面の塊（`chunks_for`）: `make_nav_book.py` の `nav.xlsx`（2 行と 1 列を固定、AQ1 と A150 が最初の塊の外）を開き `resize 900 600`、`run-code` で `scroller.scrollLeft = 2560`、`scrollTop = 2900` にして 1 秒待つ。`performance.getEntriesByType('resource')` の `/api/cells` に `r=0&c=1`（固定の行の AQ）と `r=2&c=0`（固定の列の A150）が入り、screenshot の固定の行に 43、固定の列に 150 が描かれる
- 能力の確かめのブックは `XCEL_CAPABILITY_XLSX` のパスを開き、いちばん大きいシートを `--range` 無しで撮る。断られたら、文の番地の一部を `--range` で撮り、時間と PNG の大きさだけを書く。PNG は見た後に消す

## 外部の参照

`[1]Sheet1!A1` のような外部のブックの参照（`xl/externalLinks/` の控えの値で読む）を変えたときに使う。

- ブックは `~/.claude/tmp/xcel-calc/corpus/poi-src/repo/test-data/spreadsheet/ref2-56737.xlsx`（外部のブック 2 つ、シート Refs の E3:I5 に `[1]Uses!$A$1`、`[1]Defines!NR_To_A1`、`[1]!NR_Global_B2`。控えのシート 56737 は `refreshError`）と `~/.claude/tmp/xcel-calc/corpus/formulas-src/repo/test/test_files/test.xlsx`（シート CORE の B17、B18、P16〜P18、O13）。複製を開く。控えの中身は `unzip -p <ブック> xl/externalLinks/externalLink1.xml`
- 値は `GET /api/cells?name=S&r=0&c=0`（塊）か `xcel read`。`GET /api/cell` は `input` だけで値を持たない
- test.xlsx は `INFORMATION!T4` の読めない式（`#GETTING_DATA`）のため、行と列の編集と `move` を断る。編集は ref2-56737.xlsx で確かめる。何も変えない保存も、読めない式のため `xl/workbook.xml` の `calcPr` に `fullCalcOnLoad="1"` が付いて元と `cmp` で違う（ref-56737.xlsx は同じバイト列になる）
- 保存の後は、`unzip -Z1 <元> | rg '^xl/externalLinks/'` の部品ごとに `unzip -p` で元と `cmp` する。`[Content_Types].xml` は `unzip -p <ブック> '\[Content_Types\].xml'` と括弧を逃がす（そのままでは `filename not matched`）

## 罫線の色、リンクの印、replace、削除とコメント、表の続き、サーバーの見つけ方、rename-book、channels、shot

流れは `.claude/skills/verify/flows/` にある。ブックは `python3 -I .claude/skills/verify/flows/make_tbl_book.py <work> <名前>`（S に表 A1:C4 と閉じの線、E10:E12 に HYPERLINK、H1:H4 に replace の語と式、Two に値。styles.xml あり）。`<木>` は release でビルドした木。どれも `PASS`/`FAIL` の行と、最後に `ALL PASS` か `<n> FAILED` を出す。

- CLI と HTTP: `sh .claude/skills/verify/flows/cli_recent.sh <木> <work> <ポート>`（`<ポート>` から 2 つを使い、サーバーを自分で起動して止める）。`XCEL_PORT` を付けずに打ち、ブックのパスからサーバーを見つけるかも同時に見る
- 画面: ブックを作って `xcel-serve` を起動してから `node .claude/skills/verify/flows/screen_border_link_rename.js <木> <ポート> <work> <ブック名> <画像の置き場>`（版は `XCEL_VERIFY_REV`）。`#grid` の画素で、`--border-color #D9D9D9` の線（目盛り線の色と違う）、赤の外枠、リンクのセルの左下の青い三角を数え、続けて `rename-book` の後の `#file` と `document.title` を見る。名前を変えるので、流すたびにブックを作り直す。`#D9D9D9` の線は目盛り線に近い色で、screenshot を目で見ても見分けにくい。判定は画素の数で行う
- replace の知らせ: ブックを作って `xcel-serve` を起動してから `node .claude/skills/verify/flows/screen_replace_flash.js <木> <ポート> <work> <ブック名> <画像の置き場>`（版は `XCEL_VERIFY_REV`）。見えている H1:H2 を CLI の `replace` で置き換えても帯の下の知らせを積まないこと、格子を PageDown で送った後の置き換えで「の語を置き換えた」の知らせが出ること、式だけに当たる置き換えが終了コード 1 になることを見る。H 列を書き換えるので、流すたびにブックを作り直す
- channels: `python3 -I .claude/skills/verify/flows/channels_all_servers.py <木> <work> <ポート1> <ポート2>`。`HOME=<work>/home` で 2 台とチャネル 1 つを起こすので、ほかのセッションのサーバーには聞かない。空の HOME で 2 台を同時に起動すると、両方がトークンを作り、片方が 401 になる（流れは 1 台ずつ起動する）
- コメントの id、同じブックの同時の起動、空の HOME での同時の起動（トークン）、サーバーが見つからないときの断りの文、`replace -- --x y`: `python3 -I .claude/skills/verify/flows/ids_lock_message.py <木> <work> <ポート>`（`<ポート>` から 3 つを使い、`HOME=<work>/home-<n>` で起動して止める）。保存していない削除で消えたコメントが起動し直して戻るのは、保存の後にあったコメントだけ（保存の前に足して消したものは戻らず、番号も使い回さない）
- CLI とサーバーのビルドの印（`GET /api/book` の `build`）: `python3 -I .claude/skills/verify/flows/build_mismatch.py <新しい木> <前の木> <work> <ポート>`（`<ポート>` から 2 つを使い、`HOME=<work>/home` で起動して止める。`<work>` は流すたびに消して作り直す）。`<前の木>` は「スクラッチへ写す」の `git archive main` で写して release でビルドした、印を名乗らない版。印の違う組は、`<work>/odd/` に新しい `xcel.exe` を `xcel` の名前で写し、隣に前の木の `xcel-serve.exe` を `xcel-serve` の名前で置いて作る（`xcel` は realpath と同じフォルダの `xcel-serve` を組にする）
- 本物の `~/.cache/xcel/servers` で `xcel channels` を打つと、ほかのセッションの `xcel-serve` にも聞く（読むだけ）。サーバーの見つからない `xcel set` の誤りの文には、ほかのセッションが開いているブックの絶対パスが全部入る

## 片付け

```sh
kill <起動したときに控えた PID>                       # 名前やポートで止めない
playwright-cli -s=<自分のセッション> close
```

スクリーンショットとログは消さない（能力の確かめのブックの画像だけは見た後に消す）。置いた場所を報告に書く。
