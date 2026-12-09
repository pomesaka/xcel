# ブックの lint（check の提案）と、列の幅を中身に合わせるコマンド

- 状態: Draft
- 基準のコミット: d8b311560559（2026-12-07）

着手はリファクタリング（FnSpec、BookEdit など）が落ち着いてから。とくに FnSpec が main に入った後に始める（「設計」の集計の関数の判定で使う）。

## 背景

エージェントは画面を見ずに CLI でブックを書く。Excel なら緑の三角で知らせる「壊れてはいないが、たぶん間違い」に、エージェントは気づけない。今の `xcel check` が出すのは、直さないと壊れたままのもの（循環参照、指す先の無い構造化参照、読めなかった部品）だけで、xwb の `check` にある「書き方の提案」の段が無い。

2026-12-07 に画面のコメントでブックを直したとき、次の 2 つが起きかけた。

- E2:E11 に、セルごとに式を 1 つずつ書いた。1 つだけ打ち間違えても、どこにも出ない
- 表の途中に行を足したので `SUM(D2:D11)` が伸びたが、表の末尾に足していたら合計から漏れ、値はそれらしく出たまま気づけない

列の幅も、画面には「幅を中身に合わせる」（見出しの境のダブルクリックと右クリック）があるが、CLI には数で決める `xcel col-width` しか無く、エージェントは目分量で幅を決めた。

## Goals

- `xcel check` が、隣と形の違う式を提案として出す
- `xcel check` が、隣にデータがあるのに範囲から外れた集計を提案として出す
- `xcel col-width <book> <列>[:<列>] fit` で、列の幅を中身に合わせられる
- `xcel check` が、人が読む表の形の崩れ（幅の広すぎる列、折り返しの多すぎるセル、中身とずれた行の高さ、途中で切れる文字、折り返す行で下に揃ったセル）を、直し方の案と一緒に提案として出す（2026-12-09 に足した）
- `xcel row-height <book> <行>[:<行>] fit` で、行の高さを中身に合わせられる（2026-12-09 に足した。CLI で改行入りの文字を書いたエージェントが高さを推して `row-height` に数を打ち、行が中身より高すぎるブックになった）
- 提案は終了コードを変えない。今の `check` の終了コードの決まり（循環と broken_refs だけで 1）はそのまま

## Non-goals

- 提案を自動で直すこと（`--fix`）。どちらが正しい式かは、ブックの意味を知らないと決められない
- Excel のエラーチェックの規則の残り（文字として入った数、式の列に混ざった値、ロックされていない式のセル、2 桁の年など）。今回の 2 つの形で作り、出来を見てから足す
- CLI の `set` で値を書くたびに行の高さを合わせること。理由は「採らなかった案」にある
- フォントの名前と大きさを読むこと。今のモデル（`@core.Font`）は太字、斜体、色だけを持ち、画面もどのセルも同じ大きさで描く
- セルの値や位置を変えるフォーマット（並べ直し、空の行を詰める）。表計算では番地を参照する式が壊れる
- 画面の変更。画面は今の「幅を中身に合わせる」（canvas で測る）のまま

## 得たい結果

- 規則ごとにブックを作るテストで、わざと 1 つだけ形の違う式と、範囲から 1 行外れた SUM を置くと、`check` の `suggestions` にそのセルが出て、直すと消える
- コーパス（372 件）と取引先のブックで `check` を走らせ、提案の件数を規則ごとに数えて、読んで明らかな誤検出が無いかを見る（値はどこにも写さない。件数だけ）
- `xcel col-width b.xlsx E fit` の後、E 列の幅が、E 列の一番長い表示の文字が `#` にも途中切れにもならない幅になる。画面の「幅を中身に合わせる」との差を、テスト用のブックの数列で測って報告する
- `xcel row-height b.xlsx 2:9 fit` の後、改行か折り返しで 2 行以上になるセルのある行は中身に合わせた高さ（`customHeight` の無い `ht`）に、1 行の行は既定の高さになる。手で決めた高さの行も合わせる。画面の「高さを中身に合わせる」（境のダブルクリック）との差を、テスト用のブックの日本語と英語の文の列で、行ごとの行の数の違いとして数えて報告する

## 設計

### 出力の形

`check` の返事に `suggestions` を足す。

```json
{
  "circular": [...], "broken_refs": [...], "warnings": [...],
  "suggestions": [
    {"rule": "inconsistent-formula", "sheet": "見積", "at": "E7", "expected": "=C7>100", "formula": "=C7>10"},
    {"rule": "omits-adjacent", "sheet": "見積", "at": "D12", "formula": "=SUM(D2:D10)", "adjacent": "D11:D11"}
  ]
}
```

- `rule` は規則の名前（kebab-case、xwb の `check` と同じ書き方）。名前は変えない約束にする（エージェントが規則で絞るため）
- 並びはシートの順、行、列の順。同じセルに 2 つの規則が当たれば 2 件
- `read_failed`（src/view/read.mbt）は今のまま `circular` と `broken_refs` だけを見る。`suggestions` は終了コードを変えない
- 件数が多いブック向けに上限を置く（1 規則につき 1,000 件、超えたら `suggestions_truncated: true`）。上限の値は未決の点

型（src/view に置く。check は CLI とサーバーが `answer` で共有しているので、ここに置けば両方から同じに出る）:

```moonbit
pub(all) enum Suggestion {
  InconsistentFormula(sheet~ : String, at~ : @core.CellRef, expected~ : String, formula~ : String)
  OmitsAdjacent(sheet~ : String, at~ : @core.CellRef, formula~ : String, adjacent~ : @core.Range)
}
pub fn suggestions(book : @core.Workbook) -> Array[Suggestion]   // 純粋。ブックを変えない
fn Suggestion::to_json(self) -> Json
```

規則を足すときは `Suggestion` に構成子を足し、網羅の match で `rule` の名前と JSON の形を決める（文字列の規則名の表を別に持たない）。

### 規則 1: 隣と形の違う式（inconsistent-formula）

- 式を相対の形に直して比べる。src/view/formula_text.mbt の `relative_formula`（`diff` が挿入でずれただけの式を同じと見るのに使っている）を使い、新しく書かない
- 縦: 同じ列で、上と下のセルがどちらも式で、上と下の相対の形が同じで、このセルの相対の形だけが違うとき、このセルを出す。横（同じ行の左と右）も同じ決まりで見る
- `expected` は、隣の相対の形をこのセルの位置で絶対の形に戻した式。戻す関数が無ければ未決の点（`expected` を出さず、隣の番地を出す案もある）
- 出さないもの: 配列数式とこぼれる式の範囲の中のセル（同じ式が並ぶのが当たり前）、隣のどちらかが値か空のセル、表の計算列（`calculatedColumnFormula`）と違う式（これは Excel では別の規則で、今回は扱わない）
- 端のセル（列の最初と最後の式）は、片側しか比べられないので出さない。Excel も同じ（両側が一致するときだけ知らせる）

### 規則 2: 範囲から外れた集計（omits-adjacent）

- 対象の式: 集計の関数（SUM、AVERAGE、COUNT、COUNTA、MIN、MAX、PRODUCT、SUBTOTAL、AGGREGATE）の引数に、1 列か 1 行の範囲の参照が 1 つだけある式
- 集計の関数かどうかは、FnSpec の属性で持つ（`aggregates : Bool` のような欄を足す）。名前の表を check の側に別に持たない。FnSpec が入る前に着手するなら未決の点
- 範囲の端の外の 1 セル（縦の範囲なら最後の行の 1 つ下と最初の行の 1 つ上）が、数の値か数を返す式で、そのセルが集計の式のセル自身でないとき出す。`adjacent` はそのセル
- 出さないもの: 外のセルが文字（見出し）、空、エラー。範囲の外に同じ集計の式がもう 1 つある（小計の段）。外のセルがこの式を読んでいる（循環の手前）

### 規則 3〜7: 人が読む表の形（2026-12-09 に足した）

モデルの変化: あり。新しい概念は、シートから 1 回だけ導く「セルの描かれ方」（`SheetLayout`。文字、折り返すか、縦の揃え、置ける幅）と、規則の閾値（`LayoutLimits`）の 2 つ。描く行の数は、上の「文字の幅の見積もり」と `wrap_lines` を fit と同じに使い、規則の側で数え直さない。

判断の要る規則（1 つのセルに 1 つのこと、同じ列は同じ形）は入れない。どれも、セルの書式と大きさと文字だけから機械で決まる。

| 規則の名前 | 当たる所 | `at` | 直し方の案（`fix`） |
|---|---|---|---|
| `column-too-wide` | 列の幅が、全角 `max_col_chars` 字（既定 30）の幅を超える | 列（`E:E`） | 幅を上限にして折り返す: `["col-width", "E", "<上限の幅>"]` と `["format", "E:E", "--wrap"]` |
| `too-many-lines` | 折り返すセルの文字が、列の幅で `max_lines` 行（既定 2）を超える | セル | 補足の列か外の資料へ移す（ブックを変えるコマンドは出さず、`fix` は `null`、`note` に文で書く） |
| `row-height-off` | 文字のある行で、書かれた高さが、中身から見積もった高さ（fit の高さ）と `height_slack_lines` 行分（既定 1）より大きくずれる | 行（`5:5`） | `["row-height", "5", "fit"]` |
| `text-clipped` | 折り返さないセルの文字が置ける幅を超え、右のセルが空でないので途中で切れて見える | セル | `["format", "C7", "--wrap"]` |
| `wrap-bottom-aligned` | 2 行以上に折り返すセルのある行に、縦の揃えが下（既定）の値のセルがある | 行（`5:5`） | `["format", "5:5", "--valign", "top"]` |

- `fix` は、`xcel` に続けて打つ引数の並びで、ブックのパスと `--sheet` は入れない（エージェントが自分のパスを足す）。直し方が 1 つに決まらない規則は `fix: null` と `note`
- `text-clipped` は、右のセルが空で文字がはみ出して見える場合を出さない。表の題（A1 に長い題を書き、右へはみ出させる）は、よくある書き方で間違いでない
- `row-height-off` は、見積もりが画面の測りより広めなので、低すぎる側は 1 行のずれを出さない（`height_slack_lines` の分だけ許す）。高すぎる側も同じ幅で許す。手で決めた高さか中身に合わせた高さかは問わない（推して打った手で決めた高さを見つけるのが目的）
- `wrap-bottom-aligned` は、縦の揃えをモデルに読む変更（maika-a16f が `--valign` で実装中）に依る。その欄の名前と型はそちらに合わせる。入るまで、この規則は作らない
- 閾値は CLI の `xcel check --max-col-chars N --max-lines N --height-slack N` で変える。サーバーの `POST /api/read` の check も同じ欄を受け、`answer` に渡す。設定のファイルは作らない（xcel には設定のファイルが無く、1 つの閾値のために置き場を増やさない）
- 出す数は規則ごとに上限（「出力の形」と同じ 1,000 件）。行と列で出す規則は、1 つの行か列に 1 件

`lint` を別のコマンドにしない理由は、規則 1 と 2 と同じ（「採らなかった案」）。そのうえで、表の形の規則は件数が多くなりやすい（取引先のブックのような長い文の表では、`too-many-lines` が列ごとに並ぶ）ので、エージェントが `rule` で絞れることを agent-guide に書く。終了コードは変えない。

型と判定の関数（src/view/layout_check.mbt。純粋で、ブックを変えない）:

```moonbit
pub(all) struct LayoutLimits {
  max_col_chars : Int32     // 30
  max_lines : Int32         // 2
  height_slack_lines : Int32 // 1
}
pub fn LayoutLimits::default() -> LayoutLimits

/// 1 つのセルの描かれ方。文字の値と、表示の形式を当てた後の数の文字を持つ。結合の中、隠した行と列のセルは入れない
pub(all) struct LaidCell {
  at : @core.CellRef
  text : String
  wrap : Bool
  vertical : @core.VAlign   // maika-a16f の変更の型に合わせる
  avail_px : Double         // 列の幅のピクセルから左右の余白を引いた幅（画面の sv.cols.size(c) - 2 * pad と同じ）
}

/// シートの描かれ方。規則はこれだけを読む
pub(all) struct SheetLayout {
  sheet : String
  cells : Array[LaidCell]                 // 行、列の順
  col_px : (Int32) -> Double              // 列の幅（ピクセル。隠した列は 0）
  row_height : (Int32) -> @core.RowHeight? // 書かれた高さ。None は既定
  filled : (Int32, Int32) -> Bool         // 値のあるセルか（text-clipped の右のセル）
}
pub fn sheet_layout(book : @core.Workbook, sheet : String) -> SheetLayout?

// 規則ごとの判定。measure はテストで差し替える（本番は estimate_px）
fn column_too_wide(l : SheetLayout, limits : LayoutLimits) -> Array[Suggestion]
fn too_many_lines(l : SheetLayout, limits : LayoutLimits, measure : (String) -> Double) -> Array[Suggestion]
fn row_height_off(l : SheetLayout, limits : LayoutLimits, measure : (String) -> Double) -> Array[Suggestion]
fn text_clipped(l : SheetLayout, measure : (String) -> Double) -> Array[Suggestion]
fn wrap_bottom_aligned(l : SheetLayout, measure : (String) -> Double) -> Array[Suggestion]

pub fn layout_suggestions(book : @core.Workbook, limits : LayoutLimits) -> Array[Suggestion]
```

`Suggestion` に構成子を 5 つ足す（`ColumnTooWide(sheet~, cols~ : (Int32, Int32), width~ : Double, limit~ : Double)`、`TooManyLines(sheet~, at~, lines~ : Int32)`、`RowHeightOff(sheet~, row~ : Int32, height~ : Double, fit~ : Double?)`、`TextClipped(sheet~, at~)`、`WrapBottomAligned(sheet~, row~ : Int32)`）。`fix` と `note` は `Suggestion::to_json` の網羅の match で決める。`row_height_off` の fit の高さは、`row-height … fit` と同じ `fit_row_lines` と `wrap_rows_height` から出し、別に計算しない。

### 列の幅を中身に合わせる（col-width の fit）

- CLI: `xcel col-width <book> [--sheet S] <列>[:<列>] fit`。今の `default` と同じ位置の値として受ける（cmd/xcel/remote.mbt の `"row-height" | "col-width"` の枝）。`fit` は列だけ（`row-height` の `fit` は断る）
- 書き込みはサーバーの 1 点を通す（CLAUDE.md の決め）。HTTP は今の `POST /api/cols/width` の本文に `"width": "fit"` を足すのでなく、サーバーが幅を計算して今の `{"widths": [{"at", "count", "width"}]}` の形で書く。返事も今の col-width と同じ形（`before` で元に戻せる）
- 幅の測り方（src/view の純粋な関数）: 列の各セルの表示の文字（今の `read` の `text`。書式を当てた後の文字）の幅を、下の「文字の幅の見積もり」で見積もり、一番長いものに余白を足して Excel の幅にする。ピクセルから幅への変換は画面の `col_width_of_px`（web/resize.mbt）を src/view に移して両方で使う。結合の中のセル、隠した行、折り返すセルは測らない（画面の `fit_text` と同じ決まり。web/resize.mbt）
- 画面は canvas で実際の字形を測るので、CLI の幅は画面の結果とずれる。ずれは「得たい結果」で測って報告し、大きすぎれば未決の点の案に移る
- 文字が無い列は幅を変えない（画面の `fit_col_width` が None を返すのと同じ）

### 行の高さを中身に合わせる（row-height の fit）

モデルの変化: あり。行の数から高さを出す決まり（`wrap_lines`、`wrap_rows_px`、`row_height_of_px`）は画面の web/wrap.mbt と web/resize.mbt にあるものの写しでなく移動で、新しい概念は「文字の幅の見積もり」1 つ。守る決まりは、見積もりが画面の canvas の測りより狭くならないこと（狭いと行が足りず、文字が切れる）。

- CLI: `xcel row-height <book> [--sheet S] <行>[:<行>] fit`。`default` と同じ位置の値として受ける（cmd/xcel/remote.mbt）。pomesaka の案の `xcel fit <book> <範囲> [--rows|--cols]` にはしない。列の幅の `fit` と同じく、書く口、返事、元に戻し方が `row-height` と同じなので値の 1 つにする（「採らなかった案」の `xcel fit` と同じ理由）
- 書き込み: サーバーが範囲の行ごとに、行の全部の列のセルから一番多い描く行の数を数え、1 行までなら既定の高さ（`null`）、2 行からは中身に合わせた高さ（`"fit": true`）で、今の範囲の並び `{"heights": [...]}` の形で書く。画面の `fit_row_span` と同じ決まりで、手で決めた高さの行も中身に合わせた高さに変える（Excel の「行の高さの自動調整」と同じ。高さを推して打った行を直すのがこのコマンドの目的）。画面と違い、サーバーはシートの全部のセルを持つので、塊の数の上限（`fit_chunk_limit`）は要らない
- 測るセル: 文字の値で、隠した列でなく、結合の中でないもの（画面の `fit_lines` の `text_at` と同じ）。折り返すかは、セルの書式の wrapText で決める
- 返事: 今の `row-height` と同じ形（`before` に前の高さと `fit`。元に戻せる）

### 文字の幅の見積もり

画面は canvas の `measureText` で字形を測る（web/dom.mbt の `measure_text`、書体は web/main.mbt の `font_of`。11 ピクセルの Hiragino Sans）。サーバーと CLI は字形を測れないので、src/view に見積もりを置く。

```moonbit
// src/view/fit.mbt（新しいファイル。web/wrap.mbt と web/resize.mbt の決まりを移す）
pub let font_px : Double                    // 11.0。web/main.mbt から移す
pub let wrap_line_h : Double                // 14.0。web/wrap.mbt から移す
pub fn wrap_lines(text : String, avail : Double, measure : (String) -> Double) -> Array[String]  // web/wrap.mbt から移す
pub fn wrap_rows_height(n : Int32) -> Double   // n 行に要る高さ（ポイント）。今の row_height_of_px(wrap_rows_px(n))
pub fn col_width_of_px(px : Double) -> Double  // web/resize.mbt から移す
pub fn estimate_px(text : String) -> Double    // 見積もり。字ごとの幅の和
pub fn fit_row_lines(cells : Array[(String, Bool, Double)], measure : (String) -> Double) -> Int32
```

- `estimate_px` は、字ごとに 3 つの組の幅を足す。全角（East Asian Width の W と F）は `font_px`、半角の数字と英字は Hiragino Sans 11px の代表値、空白と記号は狭い値。値は、画面の canvas でテスト用の文字列を測った結果から、測りを下回らないように決める（未決の点）
- 画面も `wrap_lines`、`wrap_rows_height`、`fit_row_lines` を src/view から使い、`measure` に canvas の測りを渡す。行の分け方と高さの決まりは 1 か所になり、画面とサーバーで違うのは字の幅だけになる
- 列の幅の単位は、ECMA-376 の col の width（標準のスタイルの字の 0〜9 の最大の幅で数えた文字の数。左右の余白 4 ピクセルと格子の線 1 ピクセルを足して画素にする）。xcel は Calibri 11 の 7 ピクセルとして画素にしている（web/layout.mbt の `col_px`）。見積もりもこの画素の上で数え、全角を 2 文字と数える決め方はしない
- 食い違いの扱い: 見積もりは測りより広めなので、CLI の `fit` は画面の `fit` より 1 行多くなることがある。少ないことはない（狭い見積もりの文字列が見つかったら、見積もりの値を直すテストを足す）。画面で人が境をダブルクリックすれば、canvas の測りで書き直す。どちらも `customHeight` の無い高さなので、後から合わせ直すのを止めない

### Excel が開いたときの高さ

Excel が開いたときに `customHeight` の無い行の `ht` を使うか測り直すかを書いた Microsoft の文書は見つからなかった。実機でも確かめていない。分かったことは次の 3 つ（2026-12-09 に読んだ）。

- MS-XLSB の BrtRowHdr は、手で決めていない行（fUnsynced が 0）の高さを「MUST be ignored」と書く。xlsx の `customHeight` がこれに当たるかは書かれていない
- MS-XLSX は、`<row>` の `x14ac:dyDescent` が `customHeight` を真にする副作用を持つと書く。xcel の保存は `<row>` のほかの属性を元のまま残すので、Excel で保存したブック（行に `dyDescent` が付く）の行に xcel が中身に合わせた高さを書くと、Excel はそれを手で決めた高さとして読み、測り直さないと考えられる
- Microsoft の Q&A は、自動で合わせる規則は Excel の実装で、ファイルの形式の仕様の外にあると答えている

このため、xcel の `fit` が書いた高さが、Excel でもそのまま使われるとして設計する。今の 1 行の高さ（`wrap_line_h` の 14 ピクセル、10.5 ポイント）は画面の 11 ピクセルの字に合わせた値で、Excel の 11 ポイントの字の 1 行より低い（Excel の既定の行の高さ 15 ポイントは 1 行の分）。2 行以上の行は Excel で下の行が切れて見えることがある。これは今の画面の fit にもある食い違いで、未決の点に置く。


### 誰が何をできるか

無し。読む人と書く人の区別は今の `check` と `col-width` のまま。

### 状態と出来事

無し。`suggestions` はブックから毎回導く値で、保存しない。

### 処理の分け方

無し。どちらも 1 段の純粋な関数（ブック → 提案の並び、列のセル → 幅）と、今の口に載せる外側だけ。

### 業務の決まり

無し。

### 画面

無し。画面の「幅を中身に合わせる」は今のまま。提案を画面に出すかは、今回は決めない。

### 失敗と重なり

- `col-width … fit` を人の画面の編集と同時に打ったとき: 今の col-width と同じく、サーバーが受けた時点のセルで測って書く。後から人が長い文字を書いても、幅は追いかけない
- 開いているサーバーが無いとき: `check` はファイルを読む（今のまま）。`col-width … fit` は今の書き込みと同じく断る

## 採らなかった案

- **提案を `warnings` に混ぜる**: `warnings` は「開いたときに読めなかった部品」の文で、エージェントが規則で絞れない。形の決まった `suggestions` を別に置く
- **提案で終了コードを 1 にする**: 提案は間違いと限らない（わざと 1 行だけ式を変えた表もある）。CI やスクリプトが `check` の終了コードで止まるので、提案で落とさない
- **`xcel lint` という別のコマンド**: 壊れているものと提案を、エージェントが 2 つのコマンドで打ち分けることになる。xwb も `check` 1 つに提案の段を持つ
- **列の幅の計算を画面に頼む（CLI がサーバー経由で画面の canvas に測らせる）**: 画面が開いていないと動かず、書き込みの 1 点がブラウザに依存する
- **CLI の `set` で値を書くたびに、サーバーが行の高さを合わせる**: 画面は人が打った値の後に canvas で測って fit を送る（web/history.mbt の `with_fit`）ので、サーバーも合わせると画面の書き込みでは 2 回合わせることになる。画面の書き込みだけ外すには、呼び手で決まりを切り替える旗が要る。set の返事と元に戻すにも高さが混ざる。困りごとは、エージェントが合わせ方を知らずに数を推したことなので、`row-height … fit` と、ずれを見つける `row-height-off` の提案で足りる。手で決めた高さの行は、値を書いても合わせない（画面の fit の決まり）ので、自動にしても推して打った行は直らない
- **行の分け方と見積もりを cmd/xcel-serve に置く**: 画面の決まり（web/wrap.mbt）と 2 か所になる。src/view に移して、画面は測りだけを渡す
- **`xcel fit` という新しいコマンド**: 幅の書き込みは col-width と同じ口・返事・元に戻し方なので、値の 1 つ（`default` と並ぶ `fit`）にする

## 未決の点

- 2 行目からの 1 行の高さ。今の 14 ピクセル（画面の字の大きさ）のままにするか、シートの既定の行の高さ（`defaultRowHeight`。ブックの字に合わせて Excel が書く。15 や 18.75）を 1 行の高さにして Excel で切れないようにするか。推す案は後者で、画面の折り返しの描き方（`wrap_baseline`）も変わるので、画面の担当と合わせて決める。どちらの高さで Excel が切らずに見せるかは、テスト用のブックを Excel で開いて確かめる（pomesaka の手元の Excel が要る）
- `dyDescent` の付いた行を、xcel が中身に合わせた高さ（`Fitted`）として読んでよいか。MS-XLSX の文書どおりなら Excel には手で決めた高さで、xcel の読み方と食い違う。Excel が保存した行で確かめてから決める
- `estimate_px` の半角の字と記号の幅の値。画面の canvas でテスト用の文字列を測り、測りを下回らない値にする。実装の担当が測った表を PM に出す
- `LayoutLimits` の既定の値（30 字、2 行、1 行）。コーパスで件数を数えてから決める
- `inconsistent-formula` の `expected`: 相対の形から、このセルの位置の絶対の形に戻す関数があるか。無ければ作るか、`expected` の代わりに隣の番地（`like: "E6"`）を出すか。実装する担当が `relative_formula` の周りを読んで PM に提案する
- 提案の上限（1 規則 1,000 件）の値。コーパスで件数を数えてから決める
- 幅の測り方の精度が足りないとき（画面とのずれが 1 文字分を超えるなど）に、フォントの字形の幅の表（よく使う日本語フォントの代表値）を持つか。得たい結果の測りの後に PM が決める
- FnSpec より前に着手するときの、集計の関数の判定の置き場

## 実装の前に確かめること

- 基準のコミットから `main` が進んでいたら、「設計」で触れたファイル（src/view/read.mbt、src/view/formula_text.mbt、cmd/xcel/remote.mbt、web/resize.mbt、web/wrap.mbt、cmd/xcel-serve/size.mbt、src/core/style.mbt の縦の揃え、src/formula の FnSpec）の差分を確かめる。前提が変わっていたら、実装の前に報告する
- 「未決の点」が残っていたら、実装の前に聞く
- 設計と実際のコードが食い違っていたら、どちらかに合わせて進めず、食い違いを報告する

## 実装が終わったら

- `suggestions` の形、規則の名前と決まり、`col-width … fit` を docs/agent-guide.md に書く。xcel のスキル（dotclaude の skills/xcel/SKILL.md）の「書くとき」に、書いた後に `check` の `suggestions` を見る一行を足すよう PM に知らせる
- 規則の決まりの理由と採らなかった案（終了コードを変えない、warnings に混ぜない）は、`Suggestion` と `suggestions` の上のコメントに移す
- 移し終えたら、同じ変更の中でこのファイルを消す
