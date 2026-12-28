# CLAUDE.md

xcelは、ローカルで動くExcel互換の表計算。`.xlsx`を正本として開き、人とClaude Codeが同じブックで一緒に作業する。エージェントはCLIで読み書きし、人はブラウザで見て直し、画面のコメントをClaude Codeへ送る。何を作るかは[README.md](README.md)、守る振る舞いは[docs/requirements.md](docs/requirements.md)にある。

最初の到達点は、READMEの「到達点」の1（読む）。

## コマンド

```sh
mise install                         # MoonBit を入れる
moon test --target native            # テスト（js は --target js）
moon test -p pomesaka/xcel/src/core  # 1パッケージだけ
moon run cmd/xcel -- <引数>           # CLI を動かす
./scripts/check.sh                   # マージの前に通す。整形、.mbti の更新、native と js の警告（1 つでも落ちる）とテスト
python3 -I scripts/shot-e2e.py       # xcel shot を偽の Chrome で端から端まで確かめる。land.sh が src と cmd のソースか web か scripts/shot-e2e.py の変更で回す。始めに release でビルドする
scripts/install.sh                   # main の xcel と xcel-serve を ~/.local/bin に置く。land.sh が毎回呼ぶ。ほかのプロジェクトは dotclaude の xcel スキルで使う
scripts/serve-bench.sh <book.xlsx>   # サーバーを実際のブックで測る（開く時間、常駐、塊を返す時間）。release でビルドしてから
scripts/edit-bench.sh <book.xlsx> …   # 編集（set、undo、行、移動、保存）の時間と RSS を測る
scripts/save-validate.sh [--book <book.xlsx>]  # 編集して保存したファイルを ECMA-376 の XSD と部品の整合で確かめる。land.sh が src と cmd のソースか、このスクリプトの変更で回す
python3 -I scripts/channel-e2e.py     # コメントのチャネルを偽の Claude Code で端から端まで確かめる。land.sh が src と cmd のソースか、このスクリプトの変更で回す。始めに release でビルドする
```

mise を有効にしていないシェルでは、`mise exec -- moon …`の形で打つ。MoonBitの書き方は、雛形が置く`AGENTS.md`の決め（`///|`で区切るブロック、`_test.mbt`と`_wbtest.mbt`、`moon info`で`.mbti`を更新）に従う。

## パッケージの分け方

依存は上から下へだけ向く。`src/`の下は、ブラウザでも動かすので、native専用のAPI（ファイル、プロセス、ソケット）を使わない。ファイルを読むのは`cmd/`だけで、`src/`はバイト列を受け取る。

| パッケージ | 持つもの |
|---|---|
| `cmd/xcel` | CLI。引数の解釈、ファイルの読み書き、JSONの出力。`set`、`replace`、`rename-book`、`move`、`sort`、`fix`、`changes`、`save`、`comments`、`reply`、`resolve`は動いている`xcel-serve`を通す。`new`はまだ無いファイルに空のブックを作り、サーバーを通さない。読むコマンド（`sheets`、`read`、`table`、`cf`、`validations`、`find`、`check`、`drawing`。`drawing --as graph`は構成図として読む形）は、そのブックを開いた`xcel-serve`があれば`POST /api/read`で聞き、無ければファイルを読む（`remote.mbt`の`run_read`）。`xcel channel`はClaude CodeのチャネルのMCP stdioのサーバー（xwbと同じく届けるだけで、道具を持たない。返事は`xcel reply`と`xcel resolve`で書く）。動いている`xcel-serve`の全部につなぎ、2秒ごとに見直す。native`shot`は、動いている`xcel-serve`と headless の Chrome で、範囲の格子を PNG にする（`shot.mbt`。Chrome は`XCEL_CHROME`か既定の置き場で探し、CDP は使わない）。書き込みは、サーバーの`/api/book`の`build`が組の`xcel-serve`の印と違うか無ければ送らない（`remote.mbt`の`check_build`。`save`と読むだけの操作は warning を出して送る）。 |
| `cmd/xcel-serve` | ローカルのHTTPサーバー。`xcel-serve <book.xlsx>`でブックを開いて再計算し、画面のjs、シートの形、64行×32列の塊ごとのセル、SSEの変更の口を出す。書き込みの口（`POST /api/set`、書式の`/api/format`、行と列の口、行の高さと列の幅の口、結合の`/api/merge`と`/api/unmerge`、入力規則と条件付き書式の規則の`/api/validations`と`/api/cf`、シートの`/api/sheets/*`）を持ち、版と人の変更の記録、最後に保存した版（`saved_version`。保存が通ると`event: saved`を流す）を持つ。置き換えの口（`POST /api/replace`）は`replace.mbt`。開いたブックの置き場（`BookPlace`。名前の変更`POST /api/book/rename`はxlsxとコメントのファイルと記録を一緒に動かし、`event: renamed`を流す。保存とコメントの書き出しと同じlockを取る。renameは動かす前に新しい名前のブックのロックを取り、動かした後に元の名前のロックを放す）は`place.mbt`。ブックのフォルダの下の.mdと.htmlを出す`GET /files/`の口は`files.mbt`（トークンはcookieで受ける）、書式の口は`format.mbt`、固定の口（`POST /api/freeze`）は`freeze.mbt`、大きさの口は`size.mbt`、行と列の隠れの口（`/api/rows/hidden`、`/api/cols/hidden`）は`hidden.mbt`、オートフィルターの口（`POST /api/autofilter`）は`filter.mbt`、結合の口は`merge.mbt`、範囲の移動の口（`POST /api/move`）は`moves.mbt`、並べ替えの口（`POST /api/sort`）は`sort.mbt`、check の提案を直す口（`POST /api/fix`。値と書式を 1 つの版で当てる）は`fix.mbt`、検索の口（`GET /api/find`）は`find.mbt`、読むコマンドの口（`POST /api/read`）は`read.mbt`、規則の口は`rules.mbt`、シートの口は`sheets.mbt`。書き込みの口の形は`(String) -> Result[Outcome, Refused]`で、本文は`admit_body`で受ける（JSON と本文の形を読み、`Edits::admit`で base を確かめて`Fresh`を返す。`Version::admit`を呼ぶのは`Edits::admit`だけ）。断りの文と`Refused`は`refused.mbt`（削除で消えるコメントの断りの`open_comments_refused`も）。コメントの口とチャネルの届け先は`comments.mbt`。人とエージェントの変更の記録は`changelog.mbt`の`ChangeLog`で、`Edits`が`human`（`GET /api/changes`）と`agent`（`GET /api/agent-changes`、`POST /api/agent-changes/clear`は画面の「一覧を空にする」）を持つ。`--demo`は手で組み立てたブック。native撮影の口（`POST /api/shot`、`GET /api/shot/spec`、`POST /api/shot/done`、`GET /api/shot/result`）と撮影の印（`ShotTickets`。印は撮るシートの形と塊、spec、done だけを通し、結果を返すか 60 秒で消える）は`shot.mbt`。撮影のページ（`GET /shot`）は格子の canvas だけの HTML で、トークンを求めない。 |
| `cmd/xcel-serve/version` | サーバーのブックの版と最後に保存した版（`Version`）。欄は外から書けず、版を上げるのは`Version::bump`だけ。bump は、書き手が読んだ版（base）を確かめた証（`Fresh`。`Version::admit`だけが作る）を受け、上げた証（`Bumped`）を返す。native と js（止まるテストを js で確かめる） |
| `cmd/local` | CLIとサーバーが同じに決める手元の決め（ポート、`~/.cache/xcel/token`の置き場、ブックの絶対パスの比べ方、動いている`xcel-serve`の記録。記録は`~/.cache/xcel/servers/<ポート>`にPIDと開いたブックを書き（前の版のPIDだけの形も読む）、生きているかは`process.c`のCスタブで見る。`xcel shot`の使い捨てのプロファイルの置き場（`shot_profile_dir`）と、残ったものを消す`sweep_shot_dirs`も持つ。ブックごとのロック（`book_lock.mbt`の`hold_book`。`~/.cache/xcel/locks/<パスのFNV-1a>.lock`をflockで取り、`xcel-serve`が開いている間持つ。同じブックの2台目の同時の起動を断る）もここ。CLIは`lookup_server`で、渡したブックを開いたサーバーのポートを決める。動いているサーバーに開いたブックを聞くのは`ask_servers`で、CLIのつなぐ先と、`xcel-serve`の2台目の断りがこれを通す。`XCEL_PORT`があればそのポートだけを使う）。ビルドの印（`build.mbt`。自分の実行ファイルの中身のFNV-1aの`own_build`と、CLIと組になる`xcel-serve`を決める`paired_server_exe`、その印の`paired_server_build`）もここ。native |
| `web/` | ブラウザの画面。上の帯のシートのタブと数式バー、canvasに見える範囲の塊だけを取って描く格子。セルと範囲を選んで直し、元に戻す。⌘矢印（値の端へ。端はサーバーの`GET /api/edge`が`src/view/edge.mbt`で決める）、Home、⌘Home、PageUp と PageDown（⌥ で横）で動く（決まりは`keys.mbt`）。⌘A は値の続く範囲（`GET /api/region`）を選び、もう一度でシートの全部を選ぶ。左上の角を押すとシートの全部（`select_all.mbt`）。コメントのパネル（範囲に書いてClaude Codeへ送る、返事を読む、解決にする。返事の文の中の番地は押すとそのセルへ移る（拾う決まりは`src/view/text_refs.mbt`）。書く枠から送れたら、そのやりとりをパネルに開く（狭い幅では開かない。返事が届いても開かない）。続けて書く欄の書きかけはやりとりごとに残す（`CommentPanel.reply_drafts`））。パネルの左の境目で幅を変え、localStorageの`xcel.panel-width`に覚える（`panel_width.mbt`）。帯の右の保存のボタンと ⌘S（`save_ui.mbt`。保存していない変更は、サーバーの`version`と`saved_version`の差で決め、印をボタンとタブの題に出す。`xcel save`の`event: saved`で消える）。数式バーの右の書式の帯（先頭の元に戻すとやり直すのボタン（押せるかは描くたびに History の列で決める）、太字、罫線のメニュー（`border_items`。`POST /api/format`の`border`と`line`）、塗り、揃え、表示の形式（メニューは`num_fmt_items`）、小数の桁を増やす・減らす（次の形式は`@core.step_decimals`）を`POST /api/format`で当てる。ボタンには打つ先のセルの書式（`/api/cell`の`format`。表示の形式の文字は`num_fmt`）を出す。styles.xml の無いブック（`/api/book`の`can_format`が偽）では押せない）と、結合と解除のボタン（`merge_ui.mbt`）、オートフィルターを付けて外す「フィルター」と ⌘⇧L（1 つのセルなら`GET /api/region`で範囲を聞く。`filter_ui.mbt`の`toggle_filter`）。列と行の見出しの境のドラッグとダブルクリックで大きさを変える（`resize.mbt`。文字の幅は画面で測る）。⌘F で検索、⌘H か Ctrl+H で置換の面を格子の右上に開く（`find_ui.mbt`。探す決まりは`src/view/find.mbt`でサーバーと CLI の`xcel find`と同じ）。オートフィルターの範囲の見出しのセルに ▼ を描き、押すと値の一覧と比べる条件のメニューを開き、1 列を直したフィルター全体を`POST /api/autofilter`に送る（`filter_ui.mbt`、決まりは`filter.mbt`）。行と列の見出しを押すと丸ごと選び、右クリックのメニューで挿入、削除、隠す、表示する、高さと幅を送り、ここまで行（列）を固定、固定を外すを選ぶ。セルの上のメニューは、切り取り、コピー、貼り付け（`navigator.clipboard.read`。読めなければ ⌘V を頼む）、挿入と削除（2 段目で、セルを右か下へずらす、左か上へ詰める（`POST /api/cells/*`）か、行か列を丸ごとかを選ぶ）、内容のクリア、並べ替え、コメント、書式の帯を開く（`context_ui.mbt`、決まりは`context.mbt`。キーと同じ項目はキーの受け手と同じ関数を呼ぶ）。シートのタブの「+」で足し、ダブルクリックか F2 で名前を変え、右クリックのメニューの削除は確認の dialog の後に消す。タブのドラッグとメニューの「左へ移す」「右へ移す」で並べ替える（落とした所から全部の並びの位置を決めるのは`sheet_drop_index`。隠したシートは前の見えるタブとの前後を保つ）（`sheets_ui.mbt`）。式を打っている間、参照を色分けし、範囲を格子に同じ色の枠で描く（`refs_ui.mbt`。参照の読み方は`src/view/formula_refs.mbt`）。`=`、演算子、`(`、`,` の後ろでは、矢印キー、押す、ドラッグで参照を差し込み、F4 で `$` を回す（`point_ui.mbt`。決まりは`src/view/formula_edit.mbt`）。打っている語で始まる関数の名前を候補に出し（↑↓ で選び Tab で確定）、caret を囲む呼び出しの引数名を太くして見せる（`suggest_ui.mbt`。名前は`@formula.implemented_function_names`、引数名は`@formula.function_args`だけから引く）。xlsx のメモのあるセル（塊の`FLAG_NOTE`）の右上に三角を描き、打つ先かポインタを載せたセルのメモをセルの右の札に出す（`note_ui.mbt`。読むだけ。xcel のコメントの印はセルの左上の角の、横に長い 4 分の 1 の楕円）。⌘-クリックしたセルのリンクを、塊の`links`からその場で開く。リンクのセルにポインタを載せると、行き先と開き方の札をセルの下に出し、⌘（Mac の外は Ctrl）を押している間は指のカーソルにする（`link_ui.mbt`）。行き先のあるセルは左下に三角を描く（`draw_link_corners`、描くセルは`link_mark_cells`）。行き先はHYPERLINKの式、xlsxのハイパーリンクの部品、値の文字の順で決め、決まりは`src/view/link.mbt`の`cell_link`にある。相対パスの.mdと.htmlは、サーバーの`GET /files/`で開く。ほかの書き手（CLI、ほかの画面）の変更は格子で光らせ、見えていない所なら帯の下に浮く札に知らせを積む（帯の高さと格子の位置は変えない）（`flash_ui.mbt`）。積もった知らせを押すと、コメントのパネルと同じ置き場にエージェントの変更の一覧を開く（`agent_ui.mbt`）。元に戻すの列は`history.mbt`、返事を待つ書き込みの列は`writes.mbt`、帯の知らせ（つながり、読み込みの失敗、操作の断り）は`Notices`、開いているメニューは`popup.mbt`の`Popup`。状態はMoonBitが持ち、DOMはextern "js"の薄い束縛で触る（パネルはMoonBitが作ったJSONのとおりに組む）。帯とパネルの色と寸法はui-designのlumaのテーマのtoken（`cmd/xcel-serve/theme/`を`scripts/gen-theme.sh`で`theme.mbt`に写す）。js撮影のページ（`/shot`）は`shot.mbt`の`shot_main`で、main が path を見て分ける。SSE を張らず、範囲を`draw_block`で 1 回描いて PNG を返す。塊の選び方は`chunks_for`で画面と共有する。 |
| `web/edit` | 画面の打つ先のセルの編集の状態（`Edit`、`EditMode`、`Typing`）と出来事の関数。web からは組めず、出来事の関数が返した値でしか置き換えられない。入力規則の確かめの返事を待つ間も次のセルで打て、確かめの答えはほかのセルで打っている編集を奪わない。js と native |
| `cmd/calc-bench` | 手元の計測。合成のブックで再計算の時間を測る。native |
| `cmd/open-bench` | 手元の計測。実際のブックを、サーバーが開くのと同じ順（xlsx を読む、`Calc::new`、`recalc_missing`）で n 回開き、段ごとの時間の中央値を出す。くり返すので`sample`を当てて内訳も見られる。native |
| `cmd/calc-compare` | 手元の確かめ。実際のブックの保存された値と再計算の値を比べ、件数と関数の名前だけを出す。native |
| `cmd/xml-roundtrip` | 手元の確かめ。xlsxのXMLの部品を全部往復させ、元と比べる。native |
| `cmd/write-check` | 手元の確かめ。実際のブックの1つのセルに数を書き、変えたセルと下流だけを計算して保存する。件数だけを出す。native |
| `src/comment` | 人がセルや範囲に付けたコメントと、人とClaudeのやりとり。ファイルの形（`<book>.xlsx.xcel.json`）の読み書きと、Claudeへ届ける中身。置き場とチャネルはサーバー（`cmd/xcel-serve/comments.mbt`）が持つ。削除で範囲が全部消える未解決のコメントは`Comments::open_lost_by`（サーバーの`apply_rows`がエージェントの削除を断るのに使う） |
| `src/view` | 人の見方で読む形（`table`、`diff`、`dump`、セルの表示）と、規則の読む形と書く形の JSON（`rules.mbt`）。固定の口の本文と返事（`FreezeBody`、`FreezeReply`）は`freeze.mbt`。下線の無いリンクの規則は`suggest_sheet.mbt`の`unstyled_link_cells`。`xcel replace`の置き換えの計画（`replace_plan`。式、こぼれた先、配列数式と結合の中、文字でない値は置き換えない）と返事の`ReplaceReply`は`replace.mbt`。setの返事の`hints`（上の行の書式が無い新しい行の知らせ）は`set_hint.mbt`の`set_hints`。`read --with-format`の書式は`read_format.mbt`の`format_json`。`doubled-bottom-border`の当たるセルは`suggest_sheet.mbt`の`doubled_bottom_cells`（insert-rowsはExcelのまま、閉じの線はcheckとfixで直す）。読むコマンドの答え（`read.mbt`の`answer`。CLIのファイルとサーバーの`POST /api/read`が同じ関数を通す）。Claude の返事の文から番地を拾う決まり（`text_refs.mbt`の`text_parts`。画面のコメントのパネルが使う）。set のセル 1 つの書き込みを、今のセルと書式の表に照らして、書く、書かない理由、書式の決め方に分ける Excel の決まり（`write_plan.mbt`の`plan_write`。サーバーの`apply_set`が呼ぶ）。`xcel check`の提案の規則の登録（`check_rule.mbt`の`CheckRule::spec`。`xcel rules`と agent-guide の規則の表はここから出し、`scripts/check.sh`が`scripts/rules-doc.py`で食い違いを止める）と、提案を探す純粋な関数（`suggest.mbt`の`suggestions`。セルとシートの属性だけで決まる規則は`suggest_sheet.mbt`）と、`xcel fix`の直しの並び（`fix.mbt`の`fix_edits`）。CLIとサーバーが共有する。口の返事の型（`*Reply`、`/api/sheet`の`SheetShape`、`event: saved`の`SavedEvent`）は、サーバーが`to_json`で書き、画面とCLIが`of_json`で読む。読めない返事は既定の値で埋めずに`Err`にする（欄を読む共有の関数は`reply.mbt`）。版を上げるSSEのeventの data は`change_event.mbt`の`Change`と`ChangeEvent`、番地の並びの版は`rows_layout.mbt`の`RowsLayout`。依存はcore、drawing、url、xmlと、式を見せる綴りのためのformula（テストは見本のブックを開くのに xlsx と testbook も使う）。段Cの規則（列の幅、行の高さ、折り返し）は`layout_check.mbt`と`layout_fix.mbt`にあり、どちらも`TextLayout`（`fit.mbt`）を読み、行の数は`TextLayout::row_lines`で数える。撮影の口の本文と返事（`ShotRequest`、`ShotSpec`、`ShotOutcome`、`ShotPoll`）と、撮る範囲と PNG の大きさを決める`shot_plan`（`shot.mbt`。サーバーの断りと撮影のページの canvas が同じ関数を通る）。シートの形から行と列のピクセルを出すのは`SheetShape::row_px_list`と`col_px_list`。 |
| `src/xlsx` | xlsxの部品（ブック、シート、共有文字列、スタイル、条件付き書式、入力規則）と`core`のモデルの間の変換。図の部品を読む値にする（`drawing_read.mbt`の`Book::drawing`。開いたときの部品を覚え、記録した行の編集でアンカーを今の番地にする）。解釈しない部品の保持。保存は、元の部品を読み直したシートとモデルを比べ、変わった`<c>`だけを書き換える。書式で文字の太さ、斜体、色、下線（`Font.underline`は`<u>`の写し）を替えたフォントは、元の`<font>`を写して変わった子だけを書き換える。固定は1つめの`<sheetView>`の`<pane>`とactivePaneの`<selection>`を作り直して書く（`views.mbt`）。行の編集の当て直しは`lines.mbt`の`freeze_views`がpaneの属性だけをずらし、固定が全部消えるときは`views.mbt`で作り直す。行の挿入と削除とシートの編集は、ブックが記録した編集を読み直した部品に当て直してから比べる（`lines.mbt`、`sheets.mbt`）。表、メモ、図の部品の位置も、同じ編集を当て直して書く（`placed.mbt`）。入力規則と条件付き書式の規則は、変わった組だけを書き直す（`rules_write.mbt`）。メモとスレッドのコメントは、本文と書いた人をセルの`note`に読むだけで書かない（`notes.mbt`。位置は`placed.mbt`が部品の中で当て直す） |
| `src/calc` | ブックの再計算。依存のグラフ、変えたセルから下流だけの再計算、揮発性の関数、評価で決まる参照（OFFSET などが評価で作った範囲を、前の評価の結果として依存に覚え、評価のたびに差し替える）、循環参照の検出。条件付き書式と入力規則の評価器も作る。式のセルへの書き込みは`Calc::set_cell`だけを通し、番地を変える編集（`@core.BookEdit`の行の挿入と削除、シートの編集、範囲の移動、行の並べ替え）は`Calc::apply`だけを通し（元に戻す控え`Restorable`も返し、`Calc::undo`で戻す。`edit_lines`、`move_range`、`sort_rows`などはそれを呼ぶ薄い関数）、行と列の隠れは`Calc::set_hidden_spans`（範囲が 1 つなら`set_hidden`）だけを、オートフィルターは`Calc::set_auto_filter`だけを、結合は`Calc::merge`と`Calc::unmerge`だけを通す。`Calc::new`がブックの Calc の書き込み口（`@core.CellWriter`）を取り、これらの口はそれで書く |
| `src/formula` | 数式の字句、構文、評価。関数の実装。関数ごとの属性（引数、接頭辞、揮発性など）と本体は`spec.mbt`の`FnSpec`が1件で持ち、各ファイルの`*_specs`を`registry()`がつなぐ。引数の数は`params`から導く。`params`の`Documented`は Microsoft の各関数の文書の Syntax と照らしたものだけを入れる（関数を足したら、照らしてから足す） |
| `src/drawing` | xlsxの図（描画の部品）を読むための値の型（`SheetDrawing`、`Item`、`Anchor`、`Box`、`Body`）と、純粋な計算（グループの変換`Box::in_group`、線の端`Box::ends`、種類ごとの数）と、構成図として読む形（`graph.mbt`の`SheetDrawing::graph`。線分をつないだ経路、端と見出しの候補、分かれ目。決める値は同じファイルの定数）。手順の番号らしい図形には`marker`を付け、候補の上限に数えない。モデルには入れず、xlsxの`Book::drawing`が作り、viewが`xcel drawing`と`xcel sheets`の答えにする。依存はcoreだけ |
| `src/core` | ブックのモデル（セルのアドレス、値、エラー値、日付のシリアル値、表示の形式）。セルと式、隠れ、オートフィルター、結合、番地の編集を書く口は`Sheet`と`Workbook`の外に出さず、2 つの道だけで書く（`draft.mbt`）。ブックに入る前のシートは下書き`SheetDraft`で書いて`Workbook::add_sheet`で入れ、入ったシートはセルの書き込み口`CellWriter`で書く。書き込み口は、Calc が 1 つのブックで 1 回だけ取る`Workbook::claim_writer`と、Calc を作る前にブックを組み立てるテストだけが何度でも取る`Workbook::setup_writer`の 2 種類で、Calc が取った後の組み立ての書き込み口は止まる。ブックに入れた下書きに書くのも止まる。名前と表（`Workbook::add_defined_name`、`add_table`）も、Calc が書き込み口を取った後に足すと止まる。名前（シート、表、定義された名前、表の列、LET と LAMBDA の名前）は`names.mbt`の`name_key`と`same_name`でだけ比べ、シートの編集の後の行方は`sheet_after`で決める（`.to_lower()`で比べる所は`scripts/lint.sh`の`rule_names`が止める） |
| `src/url` | URL の %xx の逃がし方と戻し方（`percent_encode`、`percent_decode`）。ブックのモデルに依らない文字列の変換で、依存を持たない。view（口のクエリ）、formula（ENCODEURL）、サーバー（クエリを読む）が使う |
| `src/testbook` | テストだけが使う。値が作り物のテスト用のブックを組み立てる |
| `src/xml` | XMLの読み書き。読んだものを、書き戻したときに意味が変わらない形で持つ |

zipとdeflateは、標準ライブラリの`moonbitlang/core/archive/zip`（実験的なパッケージ）を使う。`write(preserve=true)`で、変えていないエントリーを圧縮したバイト列のまま写せる。

## 並行して作業するときの決まり

このリポジトリは、PMのセッション（エイリアス`xcel-pm`）が作業を振り、ほかのセッションがjjのワークスペースで実装する。リモートは無く、`main`のブックマークがtrunk。

- 担当のパッケージの外を直すときは、先にPMに知らせる。2つのセッションが同じファイルを直すと、取り込むときに衝突する
- 同じ手順（版を上げる、口の path、式の書き換えなど）を3か所めに写すときは、写さずに共通の関数か型へ寄せ、置き場が担当の外ならPMに知らせる。衝突を避けて写し続けた結果、同じ手順が10か所を超えて散った
- 終わったら`./scripts/check.sh`を通し、`review-code`のスキルで差分を見て直し、`jj commit`で区切り、変更IDと、何を確かめたかをPMにSendMessageで送る。`main`は動かさない。PMは差分を読んで`scripts/land.sh <変更ID>`で`main`に入れる。`code-review`のエージェントと`verifier`は、まとまった作業が終わったときにまとめて回す（pomesakaの指示、2026-12-08）。`land.sh`はロックを取って1つずつ走り、止まったときは`main`を動かさず作業コピーを`main`に戻す。`check.sh`は設計の散らばりを止めない
- テスト用のxlsxは、テストのコードの中で組み立てるか、値の無い複製を`testdata/`に置く
- PMの取り込みと`main`への文書のコミットは、gitと同じ場所にある既定のワークスペースでなく、PM用のワークスペース（`pm-land`）で行う。既定のワークスペースで`jj`を打つとgitのHEADが動き、ほかのワークスペースの`jj`がそれを取り込んで作業コピーの親を付け替え、同じ変更が2つに分かれた
- 担当は自分で`main`の上へ載せ直さない（`jj rebase`を打たない）。PMの`scripts/land.sh`は、担当のコミットを書き換えず、`main`とのマージのコミットを作って入れる。担当は自分のコミットの上で続けてよい。`main`の新しい変更が要るときは、PMに言えば、作業コピーの親に`main`を足す（`jj new <自分の変更> main`）。分かれた（divergent）ときは、直さずにPMに知らせる

## 道具

- MoonBitは`mise install`で入れる。mise の公式の登録に無いので、第三者製のvfoxプラグイン（`vfox:maya0513/vfox-moonbit`）を使う。版は`mise.toml`で`1.0.0-rc1`に固定している。`latest`は安定版の0.10系を入れる。正式な1.0.0が出たら固定を上げる
- CLIはnative、ブラウザの画面はjsでビルドする。`src/`の下は両方で通す（`./scripts/check.sh`が両方を走らせる）
- MoonBitは1.0の直前で、ネットの記事は古い文法のことが多い。言語と標準ライブラリは、公式の文書（https://docs.moonbitlang.com）と、`~/.local/share/mise/installs/vfox-maya0513-vfox-moonbit/*/lib/core`の標準ライブラリのソースで確かめる
- `String`と`StringView`の`compare`（`<`、`Array::sort`も同じ）は辞書順でなく、長さを先に比べる。`"Zed" < "Alpha"`になる。辞書順が要る所（数式の文字列の比較、名前で並べた出力）は`lexical_compare`を使う。テストの期待値を辞書順のつもりで手で並べると食い違う（MoonBit 1.0.0-rc1の`lib/core/builtin/string.mbt`、2026-12に確認）
- 名前が`panic`で始まるテスト（止まることを確かめるテスト）は、`--target native`では止まらなくても通り、`--target js`だけが「panic is expected」で落とす。止まることは js で確かめる（`./scripts/check.sh`は両方を回す）（MoonBit 1.0.0-rc1、2026-12に確認）
- `enum`の構成子は、省ける引数（`band?`のような既定の値を持つラベル付き引数）を持てない。宣言に書くと、パターンの側で「This constructor has no parameter with label band~」になる。`LineEdit`のような、テストと`web/`の多くの所で字面で組む型に欄を足すと、組む所を全部書き換えることになる。欄を足す前に、今の形を作る関数を用意して組む所をそれに寄せるか、構成子を分ける（MoonBit 1.0.0-rc1、2026-12に確認）
- 作りは、同じ作者のホワイトボードxwb（`~/github.com/pomesaka/xwhiteboard`）にならう。CLI、サーバー、画面の分け方、人の変更の記録、コメントをClaude Codeへ送るチャネルは、xwbの`CLAUDE.md`と`docs/agent-guide.md`を読んでから設計する。xwbの作業コピーは直さない

## 作りの決めごと

コードを書き始める前に決めたこと。理由は[docs/requirements.md](docs/requirements.md)にある。

- **データの形と操作の置き場を1つのモジュールにする**。サーバー、CLI、ブラウザが同じMoonBitのコードを通す。数式の評価もここに置く
- **開いているブックへの書き込みはサーバーの1点を通す**。CLIも画面も、直接ファイルに書かない。例外は、まだ無いファイルを作る`xcel new`と、往復を確かめる`xcel resave`の書く先だけ。`new`は排他の作成1回で書き、既にあるファイルには書かない（理由はrequirementsにある）
- **xlsxの解釈しない部品は、読んだバイト列のまま書き戻す**。解釈する部品を増やすときは、何も変えずに保存したファイルが元と同じに見えることを、テストのブックで確かめる
- **機能を足すときは、検査とエージェント向けの文書も同じ変更で直す**。エージェントが間違えそうな使い方（指す先が無い、矛盾する指定）を挙げ、読み込みで断るか検査に足す

## 取引先の資料の扱い

- 能力の確かめに使う実際のブックは、取引先の資料で、リポジトリに入れない。手元のパスを環境変数`XCEL_CAPABILITY_XLSX`で渡して読む
- テスト、文書、コミット、PRに、そのブックの値（セルの文字、シート名、人の名前）を写さない。使っている機能と件数は書いてよい
- テスト用のブックは、同じ機能を使い値を差し替えた複製を作り、`testdata/`に置く。`.gitignore`は`testdata/`の外の`.xlsx`を除外している

## Documentation Map

`/setup-docs` で作り直せる。

- 何を作るか、到達点: README.md
- 守る振る舞い、互換の範囲、能力の確かめ: docs/requirements.md
- CLIのコマンドと出力の形（エージェントはこれだけを読んで使う）: docs/agent-guide.md

### 変更 → ドキュメント更新

| 変更の種類 | 更新する文書 |
|---|---|
| 正本の扱い、互換の範囲、一緒に作業する決まりを変えた | docs/requirements.md |
| 到達点を変えた、終えた | README.md |
| CLIのコマンドや出力の形を変えた | docs/agent-guide.md |
