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
- `xcel check` が、人が読む表の書き方の規則（dotclaude の skills/xcel/references/table-practices.md の「機械で検出する規則」、29 件）を、規則ごとに切り替えて出す。人が読む表と機械に渡す表で、既定の組を選べる（2026-12-09 に足した。pomesaka の要望）
- 直せる規則は、`xcel fix` で規則を名指したときだけ直す。直しはサーバーの 1 点を通り、版を 1 つ上げ、元に戻せる（同上）

## Non-goals

- `check` が提案を直すこと（`check --fix`）。直すのは `xcel fix` で規則を名指したときだけ。式の規則 1 と 2 は、どちらが正しい式かはブックの意味を知らないと決められないので、`fix` でも直さない
- table-practices.md の「書き手が判断する規則」（1 つのセルに 1 つのこと、見出しの名前の中身など）。機械で決まらないので、xcel のスキルで書き手が守る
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
- 件数が多いブック向けに上限を置く（1 規則につき `--limit` 件、既定 100。超えたら `suggestions_truncated: true`。「規則の登録と表の形」で 1,000 件から下げた）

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

- 上の式を下へ写した式（`@formula.shift_formula`。Excel が式を写すのと同じく `$` の無い参照をずらし、ほかのシートの参照もずらす）が下の式と同じかで比べる。`expected` は上の式をこのセルへ写した式（2026-12-09 に実装で決めた。diff の `relative_formula` はほかのシートの参照をずらさないので、`T!A1`、`T!A2`、`T!A3` と写した列を違う形と見てしまう）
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
| `text-clipped` | 折り返さないセルの文字が置ける幅を超え、右のセルが空でないので途中で切れて見える | セル | `["format", "C7", "--wrap"]`（実装では、先に列を広げる。下の「段 C の実装で決めたこと」） |
| `wrap-bottom-aligned` | 2 行以上に折り返すセルのある行に、縦の揃えが下（既定）の値のセルがある | 行（`5:5`） | `["format", "5:5", "--valign", "top"]` |

- 上の表の「直し方の案」は、`xcel fix --rule <名前>` が当てる直しの中身。返事の `fix` には引数の並びを出さず、登録の直せるか（`"fix"` など）だけを出す（「規則の登録と表の形」の「出力の形の変わる所」。2026-12-09 に変えた）。直し方が 1 つに決まらない規則は `fix: "none"` と `note`
- `text-clipped` は、右のセルが空で文字がはみ出して見える場合を出さない。表の題（A1 に長い題を書き、右へはみ出させる）は、よくある書き方で間違いでない
- `text-clipped` は文字の値のセルだけに当てる。Excel は列に収まらない数を途中で切らず `###` で見せる（2026-12-09 に足した）
- `SheetLayout` と `LaidCell` と `sheet_layout` は、src/view/fit.mbt に置く。実装では `TextLayout` と `TextLayout::of(book, sheet, within?)` になった（`@core.SheetLayout` と src/view/grid.mbt の `sheet_layout` と名前がぶつかるため）（sana-94d7 と合わせた。row-height … fit のサーバー側も同じ `cells` を使い、測るセルの選び方を 1 か所にする）。セル 1 つの描く行の数は fit.mbt の `cell_lines` で数え、規則の側で数え直さない
- `row-height-off` は、見積もりが画面の測りより広めなので、低すぎる側は 1 行のずれを出さない（`height_slack_lines` の分だけ許す）。高すぎる側も同じ幅で許す。手で決めた高さか中身に合わせた高さかは問わない（推して打った手で決めた高さを見つけるのが目的）
- `wrap-bottom-aligned` は、縦の揃えをモデルに読む変更（maika-a16f が `--valign` で実装中）に依る。その欄の名前と型はそちらに合わせる。入るまで、この規則は作らない
- 閾値は CLI の `xcel check --max-col-chars N --max-lines N --height-slack N` で変える。サーバーの `POST /api/read` の check も同じ欄を受け、`answer` に渡す。設定のファイルは作らない（xcel には設定のファイルが無く、1 つの閾値のために置き場を増やさない）
- 出す数は規則ごとに上限（「出力の形」と同じ `--limit`）。行と列で出す規則は、1 つの行か列に 1 件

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

### 規則の登録と表の形（2026-12-09 に足した。table-practices.md の 29 の規則）

モデルの変化: あり。新しい概念は 3 つ。

1. 「表の形」（`TableShape`）。シートから導く、表の範囲、見出しの行、集計の行、表の上の題、範囲の中の空の行と列。xlsx の表（`@core.Table`）があればその写しで、無ければ値の塊から推す。守る決まりは「規則は表の範囲を自分で探さず、`table_shapes` の答えだけを受ける」
2. 「規則の登録」（`CheckRule` と `RuleSpec`）。規則ごとの名前、単位、直せるか、どの型の表で既定に入るかを、網羅の match の 1 か所で持つ。CLI の切り替え、`xcel rules` の一覧、agent-guide の表はここから出す
3. 「表の型」（`Profile`）。人が読む表（`report`）と機械に渡す表（`data`）と、型を選ばないとき（`default`。2026-12-09 に実装で足した。`--profile` を付けない check の組を、ほかの型と同じく登録の `profiles` で持つ）。規則の既定の組を選ぶ名前で、ブックには書かない

規則 1〜7 の `Suggestion` はそのまま使い、構成子を規則ごとに足す。`Suggestion::rule() -> CheckRule` を網羅の match で持ち、返事の `rule` の名前は登録から引く。

#### 表の形

```moonbit
pub(all) enum ShapeSource {
  Declared(name~ : String)   // xlsx の表（@core.Table）
  Inferred                   // 値の塊から推した
}
pub(all) struct TableShape {
  sheet : String
  range : @core.Range          // 見出しと本体と集計の行を含む
  header_rows : Int32          // Declared は headerRowCount、Inferred は推した数（0 もある）
  totals_rows : Int32          // Declared は totalsRowCount、Inferred は 0
  title : @core.Range?         // 表の上の題と説明（A1 の題、A2 の説明）。report で推したときだけ
  gaps : Array[ShapeGap]       // 範囲の中の、値も書式も無い行と列
  source : ShapeSource
}
pub(all) enum ShapeGap { Row(Int32); Col(Int32) }
pub fn table_shapes(sheet : @core.Sheet, profile : Profile) -> Array[TableShape]   // 純粋。上、左の順
pub fn TableShape::body(self : TableShape) -> @core.Range?   // 見出しと集計を除いた行。無ければ None
```

導き方（上から順に当てる）:

1. xlsx の表は、その範囲と見出しと集計の行の数をそのまま使う（`Declared`）
2. 残りの値か式のあるセルを、今の `current_region`（src/view/region.mbt。Excel のアクティブ セル領域と同じく斜めもつなぐ）で塊に分ける
3. 列の範囲が重なり、間が 1 行（か 1 列）だけ空いた塊は、1 つの表にまとめ、間の行を `gaps` に入れる。2 行以上空いていれば別の表
4. 塊の 1 行目が見出しかは、今の `guess_header` で決める。見出しの行が結合で 2 段になっていれば（結合が 1 行目から下へ延びる）、結合の下の端までを見出しの行とする（日本の帳票によくある 2 段の見出し）
5. `report` では、一番上の表の上にある、A 列だけに値のある 1〜2 行の塊を `title` に入れ、表と数えない。`data` では入れず、別の塊として数える（機械に渡す表は見出しの行から始める。デジタル庁 L3-01）。表の型で規則が逆になる所は、この 1 か所と、下の表の既定の組に寄せる

画面の ⌘A（`GET /api/region`）と並べ替えの範囲の推し方も同じ `current_region` と `guess_header` なので、表の形の推し方は画面と食い違わない。

#### 規則の登録

```moonbit
pub(all) enum CheckRule { InconsistentFormula; OmitsAdjacent; MergedCells; ... }   // 規則ごとに 1 つ。引数を持たない
pub(all) enum RuleUnit { Book; Sheet; Table; Column; Row; Cell }
pub(all) enum Fixability {
  Fixes          // 書式、幅、高さ、固定だけを変えて直す
  FixesValues    // セルの値を書き換えて直す（文字の数を数に、空白を詰める）。式が読む値が変わる
  Proposes       // 直し方の案を note に書くだけ
  Cannot         // 直し方を出さない
}
pub(all) enum Profile { Default; Report; Data }   // Default は --profile を付けないとき
pub(all) struct RuleSpec {
  name : String              // kebab-case。変えない約束
  unit : RuleUnit
  fix : Fixability
  profiles : Array[Profile]  // 既定で入る表の型
}
pub fn CheckRule::spec(self : CheckRule) -> RuleSpec   // 網羅の match。規則の決まりの理由もここのコメントに書く
pub fn CheckRule::all() -> Array[CheckRule]
pub fn CheckRule::parse(name : String) -> CheckRule?
```

名前を `Rule` にしないのは、src/core/rules.mbt と src/view/rules.mbt の「規則」（条件付き書式と入力規則）と混ざるため。

規則の一覧（単位、直せるか、既定に入る表の型、入れる順）:

| 規則の名前 | table-practices.md の規則 | 単位 | 直す | report | data | 順 |
|---|---|---|---|---|---|---|
| `inconsistent-formula` | （規則 1） | セル | 案だけ | ○ | ○ | A |
| `omits-adjacent` | （規則 2） | セル | 案だけ | ○ | ○ | A |
| `merged-cells` | セルを結合しない（方眼紙も） | シート | 案だけ | ○ | ○ | B |
| `hidden-lines` | 行や列を隠したまま残さない | シート | 案だけ | ○ | ○ | B |
| `default-sheet-name` | シート名を `Sheet1` にしない | シート | 案だけ | ○ | ○ | B |
| `empty-sheet` | 空のシートを残さない | シート | 案だけ | ○ | ○ | B |
| `number-as-text` | 数値は数値の型で入れる | 列（実装で決めた） | 値を直す | ○ | ○ | B |
| `padding-spaces` | 体裁のための空白を入れない | 列（実装で決めた） | 値を直す | ○ | ○ | B |
| `leading-decimal-point` | 1 未満の小数は 0 から書く | 列 | 直す | ○ | | B |
| `missing-thousands-separator` | 1000 以上に桁区切り | 列 | 直す | ○ | | B |
| `unit-in-cell` | 単位を見出しの括弧に書く | 列 | 案だけ | ○ | | B |
| `italic-or-underline` | 強調は太字。斜体と下線を使わない | シート | 直す | ○ | | B（下線は E） |
| `heavy-borders` | 罫線を減らす。全セルの格子と太線をやめる | シート | 直す | ○ | | B |
| `low-contrast` | 文字と塗りのコントラストを保つ | シート | 案だけ | ○ | | B |
| `column-too-wide` | 列の幅は全角 30 字ほどまで | 列 | 直す | ○ | | C |
| `too-many-lines` | 1 つのセルは折り返して 2 行まで | セル | 出さない | ○ | | C |
| `row-height-off` | 行の高さを中身の行数に合わせる | 行 | 直す | ○ | | C |
| `text-clipped` | （規則 6。一覧に無い） | セル | 直す | ○ | | C |
| `wrap-bottom-aligned` | 折り返すセルのある行は上揃え | 行 | 直す | ○ | | C（縦の揃えの後） |
| `multiple-tables` | 1 シートに表は 1 つ | シート | 出さない | ○ | ○ | D |
| `outside-table` | 表の外に何も置かない | 表 | 案だけ | ○ | ○ | D |
| `blank-line-in-table` | 表の中に空の行と列を入れない | 表 | 案だけ | ○ | ○ | D |
| `header-not-unique` | 見出しの行は全列に一意な名前 | 表 | 出さない | ○ | ○ | D |
| `header-not-distinct` | 見出しを太字か下の細線で分ける | 表 | 直す | ○ | | D |
| `number-not-right-aligned` | 数値とその見出しは右揃え | 列 | 直す | ○ | | D |
| `text-not-left-aligned` | 文字は左揃え | 列 | 直す | ○ | | D |
| `mixed-decimals` | 小数の桁を列の中でそろえる | 列 | 直す | ○ | | D |
| `mixed-date-formats` | 日付の書式を列でそろえる。和暦の略号を使わない | 列 | 直す（文字の日付は値を直す） | ○ | ○ | D |
| `banded-rows` | 縞の塗りを付けない | 表 | 直す | ○ | | D |
| `too-many-fills` | 塗りの色は少なく | シート | 案だけ | ○ | | D |
| `header-not-frozen` | 見出しの行を固定する | 表 | 直す | ○ | | D |
| `font-mixed` | 書体をそろえ、本文は 10pt 以上 | ブック | 直す | ○ | | E |
| `superscript-note` | 注の印を上付きにしない | セル | 案だけ | ○ | | E |
| `zoom-not-100` | ズームを 100% で保存する | シート | 直す | ○ | | E |

- data の既定に入れないのは、見た目の規則（揃え、罫線、塗り、幅、固定）。機械に渡す表では、見出しの固定や A1 の題が逆の規則になる（table-practices.md の冒頭）。A1 の題は上の「表の形」の 5 で、見出しの固定は data の既定から外すことで扱う
- 単位がシートの規則は、セルが多くても 1 シートに 1 件で、`count`（当たったセルの数）と `samples`（最初の 5 つの範囲）を付ける。結合、罫線、塗り、斜体は帳票では全セルに当たりうるので、セルごとに出さない
- 単位が列と表の規則は、表の形の本体の列で数える（D）。B の列の規則（`leading-decimal-point` など）は、表の形を待たず、シートの列で数の値のあるセルを見る
- 段 B の実装で決めたこと（2026-12-09、公開のテスト用のブック 341 冊と取引先のブック 1 冊で数えた）
  - `number-as-text` と `padding-spaces` は列の単位にした。セルの単位では、数を文字で書き出したデータの列がそのまま当たり、コーパスで 17,052 件と 7,987 件になった
  - `number-as-text` は、`set` と同じ読み方（`parse_typed_number`）で数になる文字に当てる（`30%`、`$1,234` も）。文字で持つのが正しい数（先頭が 0 の 2 桁以上の整数、有効桁が 15 桁を超える数、列の上の見出しが番号、コード、ID などの列）は当てない（PM の指摘）。見出しは段 D の前なので、同じ列で上にある最も近い数に読めない文字で代える
  - `hidden-lines` の `samples` は、`read` の `hidden_rows` と同じ名前（`3:5`、`7`、`C:D`）
  - `default-sheet-name` と `empty-sheet` は `count` 1、`samples` 空
  - `low-contrast` の閾値は 3:1。4.5:1 では白地の灰（`#808080`）の補足まで当たる
  - `heavy-borders` の格子は、値のあるセル 20 以上でその 9 割以上が 4 辺とも線（隣のセルの向かいの辺も数える）

#### 切り替え

```
xcel check <book> [--sheet S] [--profile report|data] [--rule a,b] [--no-rule c,d] [--limit N]
           [--max-col-chars N] [--max-lines N] [--height-slack N]
xcel rules [--profile report|data]      # 登録の一覧を JSON で出す（名前、単位、直すか、既定の型）
```

- 当てる規則は、`--profile` の既定の組に `--rule` を足し、`--no-rule` を引いた組。`--profile` を付けなければ、式の規則（A の 2 つ）だけ。取引先のブックを開いたエージェントが `check` を打っても、書き方の提案は出ない
- 知らない規則の名前は断る（ほかの使い方の誤りと同じ終了コード 1、`xcel rules` を見るよう書く）。打ち間違えた規則が気づかれずに外れないため
- サーバーの `POST /api/read` の check も同じ欄（`profile`、`rules`、`no_rules`、`limit`、閾値）を受け、`answer` に渡す（`ReadQuery::Check` に `CheckOptions` を持たせる）
- 列の幅の上限などの閾値は、今の設計どおり CLI の引数で変える（`LayoutLimits`）。要望 3 の「設定で変えられる」はこれで受ける。ブックごとに覚えさせる置き場は作らない（未決の点）

#### 出力の形の変わる所

```json
{
  "suggestions": [
    {"rule": "merged-cells", "sheet": "見積", "count": 42, "samples": ["A1:C1", "A3:A5"], "fix": "propose", "note": "…"},
    {"rule": "number-not-right-aligned", "sheet": "見積", "at": "D:D", "fix": "fix"}
  ],
  "summary": {"merged-cells": 3, "number-not-right-aligned": 5},
  "suggestions_truncated": false
}
```

- `fix` は、登録の `Fixability` を `"fix"`、`"fix-values"`、`"propose"`、`"none"` で出す。規則 3〜7 で書いた、打つ引数の並び（`["col-width", "E", "…"]`）は出さない。直すのは下の `xcel fix` 1 つにする
- `summary` は、上限で切る前の規則ごとの件数。エージェントは `summary` を見てから `--rule` で絞る
- 上限は 1 規則につき `--limit`（既定 100）。前の設計の 1,000 件を下げるのは、取引先のブックで `too-many-lines` のような規則がセルごとに並ぶと、エージェントの読む量が増えるため

#### 直すコマンド（xcel fix）

```
xcel fix <book> [--sheet S] --rule a[,b] [--range A1:H20] [--dry-run]
```

- `--rule` は必須で、`--profile` や「全部」は受けない。取引先のブックの書式を勝手に変えないため（要望 1）。`FixesValues` の規則は、名指したときも、`--dry-run` で何が変わるかを先に見るよう agent-guide に書く
- HTTP は `POST /api/fix {"sheet"?, "rules", "range"?, "dry_run", "base"}` の 1 つの口。サーバーは受けた時点のブックで提案を出し直し、src/view の純粋な関数で直しの並びに変える

```moonbit
pub(all) enum FixEdit {
  Format(range~ : @core.Range, patch~ : @core.FormatPatch)   // 揃え、太字、表示の形式、罫線、塗りを外す、斜体を外す、縦の揃え、折り返す
  ColWidth(col~ : Int32, width~ : Double)
  RowFit(row~ : Int32)
  Freeze(@core.Freeze)
  Value(at~ : @core.CellRef, entry~ : Entry, expect~ : Entry)  // set と同じ plan_write を通す
}
pub fn fix_edits(book : @core.Workbook, found : Array[Suggestion], limits : LayoutLimits) -> Array[(CheckRule, FixEdit)]
```

- 当てるのは今の口と同じ関数（書式は format.mbt の patch の当て方、値は `plan_write`、幅と高さは size.mbt）。`admit_body` で受け、断る条件（直せない規則、無いシート、styles.xml の無いブックの書式、読めない表示の形式）は当てる前に全部確かめる。版は当てる前に 1 つ上げ（`bump`。値を `apply_set` の `Within` で書くため）、当てようとして書けなかったものは返事の `failed` に入れる（2026-12-09 に変えた）
- 返事は `{"version", "fixed": [{"rule", "sheet", "at", "before", "after"}], "skipped": [...]}`。`before` は今の format、size、set の返事と同じ形で、エージェントの変更の一覧（`agent-changes`）に載り、画面から 1 件ずつ戻せる
- `--dry-run` は、版を上げずに同じ `fixed` を返す
- 段 B の実装で決めたこと（2026-12-09）
  - `FixEdit` は 1 つのセルに 1 つの直しにした。`Format(sheet~, at~, patch~, border~)`（罫線は辺ごとの`BorderPatch`。太線を細くする直しは辺ごとに違うので範囲で持てない）と `Value(sheet~, write~ : CellWrite)`（set の本文の 1 件をそのまま持ち、打った形の形式も `Typed` で運ぶ）。`ColWidth`、`RowFit`、`Freeze` は、使う規則が入る段 C 以降で足す
  - `fix_edits(book, rules, sheet?, range?) -> Result[FixPlan, String]`。提案（`Suggestion`）は samples しか持たないので、規則の検出の関数を直に呼んで全部のセルを直す。同じセルの規則はまとめ、`FixPlan.edits` の 1 件が当てた規則の並びを持つ
  - 版は先に 1 つ上げ（`Version::bump`）、値は `apply_set` の `Within` で書く（並べ替えの restore と同じ道）
  - 書式の直しはエージェントの変更の一覧に載らない（`POST /api/format` と同じ）。戻すのは返事の `style_before` を format の restore に渡す。一覧から書式も戻せるようにするかは、`xcel fix` の `before` から戻す口と一緒に決める
  - 格子の直しは、値のあるセルの縦の線と、左右の隣のセルの向かいの辺を消す。縦の線を消すか、内側の線を全部消すかは pomesaka の答え待ちで、縦の線を消す案で仮に置いた
  - 返事の `skipped` は fix_edits が直さないと決めたセル、`failed` は書けなかったもの。CLI は `failed` があれば終了コード 1
- 段 C の実装で決めたこと（2026-12-16、PM と合わせた）
  - `wrap-bottom-aligned` も段 C で作った（縦の揃え`@core.VAlign`と`FormatPatch.vertical`が main に入っていた）
  - `ColumnTooWide`は 1 列 1 件（`col~`）。上限は`max_col_width`と、列の一番広い数の表示が収まる幅の大きい方（数より狭く直せず、直した後の check に残るため）
  - `too-many-lines`は`Fixability::Cannot`（`"none"`）。`Proposes`は「直す案を出すが当てない」と読めるので、直しの無い規則に使わない
  - 幅を中身に合わせる所の全部（`col-width … fit`、画面の「幅を中身に合わせる」、`column-too-wide`の数の幅の上限、`text-clipped`の広げる幅）は、`fit_col_width`で、左右の余白に加えて書体の違いの余り`fit_col_slack_px`（7 ピクセル、列の幅の 1 単位）を足す（2026-12-16、PM と合わせた）。ブックは人が Excel で開くので、xcel の画面の字形で測った幅ちょうどにすると、字の広い書体で末尾が切れる。上限（`max_col_width`）は変えず、余りを足して上限を超えるなら上限で止め、収まらなければ折り返す
  - 結合の左上のセルを、結合した見える列の幅の和で測る（`LaidCell.merge`、`span_avail_px`。2026-12-16、PM と合わせた）。`too-many-lines`は結合したセルも数え、行の高さ（`row_lines`。fit、`row-height-off`、`wrap-bottom-aligned`）は 1 行だけの結合を数える（`sets_row_height`）。`column-too-wide`、`text-clipped`、`col-width … fit`は結合したセルを見ない。前は結合を左上も含めて測らず、細い列で何行にも折り返す結合した見出しがどの規則にも当たらなかった。画面の「高さを中身に合わせる」も同じ決まりにした。2 行以上にまたがる結合の高さは見ない（FIXME）
  - `text-clipped`の直しは、先に文字が収まる幅まで列を広げ（`max_col_width`まで、今より狭くしない）、広げても収まらないセルだけ折り返す（2026-12-16、PM と合わせた）。細い列で折り返すと行が増え、直した後に直さない規則の`too-many-lines`が新しく当たっていた。agent-guide に手順を書く案は、読み落とすと同じことが起きるので取らなかった
  - `too-many-lines`は、改行で分けた段落ごとに、折り返した行の数を`max_lines`と比べる（2026-12-16、PM と合わせた）。実際のブックでは、結論の 1 文と「・」の箇条書きを改行で分ける書き方のセルが、改行だけで 3〜5 行になり、2 シート約 85 セルで約 100 件出ていた。改行は書き手の区切りで、崩れではない
  - `text-clipped`は、はみ出す先の空の列の幅を足していき、届き切る前に値のあるセルに当たれば出す。隣だけを見ると、空の隣の先で切れる文字を取りこぼす
  - 直し: `FixEdit`に`ColWidth(sheet~, col~, before~, after~)`と`FitRowHeight(sheet~, row~, before~, after~)`。行の高さは、同じ直しで当てる幅と折り返しの後の行の数から計画の中で出す（dry_run の返事と当てた返事をそろえる）。row-height-off と wrap-bottom-aligned も当てた後の並びで決める。折り返しは収まらないセルだけ、text-clipped には行の高さ合わせも添える。range と交わる列は列の全部のセルを直す
  - 返事: `Fixed.at`は`FixAt`（`Cell`、`Col`、`Row`。JSON は`C7`、`E:E`、`5:5`）。E1 で列を表すと、E1 の書式の直しと見分けられない。`FixedChange`に`Width`と`Height`（`@core.RowHeight?`）を足し、`Format`に`wrap`と`vertical`を足した
  - 閾値は`CheckOptions.limits`と`FixBody.limits`（`LayoutLimits`）。CLI の`check`は 3 つ、`fix`は`--max-col-chars`と`--height-slack`を受ける
- 固定（`Freeze`）を書く口は今は無い（モデルの `Sheet::set_freeze` だけ）。`header-not-frozen` は fix の中でだけ固定を書く。固定を変えるコマンドを別に足すかは、今回は決めない

#### 取引先のブックで件数が多くなることへの手当て

- 既定（`--profile` なし）では書き方の提案を出さない
- 帳票に多い結合、罫線、塗り、斜体はシート単位で 1 件にまとめ、`count` を付ける
- `summary` で全体を見てから絞れる。上限は既定 100
- 得たい結果のとおり、コーパスと取引先のブックで `--profile report` の件数を規則ごとに数え、多すぎる規則は既定の組から外すか、単位を粗くする。取引先のブックの値は写さず、件数だけを書く

#### 入れる順

| 段 | 中身 | 頼るもの |
|---|---|---|
| A | 登録（`CheckRule`、`RuleSpec`、`Profile`）、`--profile`、`--rule`、`summary`、`xcel rules`、agent-guide の表の検査、式の規則 1 と 2 | FnSpec の集計の属性（規則 2） |
| B | セルとシートの属性だけで決まる規則 12 個と、`xcel fix`（書式と値の直し） | 今のモデル |
| C | 幅と高さの規則 5 個（規則 3〜7）。実装済み（2026-12-16） | sana-94d7 の fit（`estimate_px`、`SheetLayout`）。`wrap-bottom-aligned` は縦の揃え |
| D | 表の形（`TableShape`）と、それを受ける規則 12 個 | 表の形 |
| E | 書体の名前と大きさ、下線、上付き、ズームを読む規則 3 個と、`italic-or-underline` の下線 | src/xlsx と src/core に読む属性を足す変更（別のモデルの変化。段ごとに設計を足す） |

A と B は今のモデルで作れ、当たる件数が多い。C は fit が main に入ってから。D は表の形の推し方をコーパスで確かめながら入れる。E はモデルに属性を足すので、着手の前に設計を足す。

### 列の幅を中身に合わせる（col-width の fit）

- CLI: `xcel col-width <book> [--sheet S] <列>[:<列>] fit`。今の `default` と同じ位置の値として受ける（cmd/xcel/remote.mbt の `"row-height" | "col-width"` の枝）。`row-height` の `fit` と同じ形
- 書き込みはサーバーの 1 点を通す（CLAUDE.md の決め）。HTTP は今の `POST /api/cols/width` の本文に `"width": "fit"` を足すのでなく、サーバーが幅を計算して今の `{"widths": [{"at", "count", "width"}]}` の形で書く。返事も今の col-width と同じ形（`before` で元に戻せる）
- 幅の測り方（src/view の純粋な関数）: 列の各セルの表示の文字（今の `read` の `text`。書式を当てた後の文字）の幅を、下の「文字の幅の見積もり」で見積もり、一番長いものに余白を足して Excel の幅にする。ピクセルから幅への変換は画面の `col_width_of_px`（web/resize.mbt）を src/view に移して両方で使う。結合の中のセルと隠した行は測らない。折り返すセルは、画面の「幅を中身に合わせる」と同じく測り、改行で分けた一番広い段の幅にする（2026-12-09 の実装で決めた。初めの案は折り返すセルを測らなかった）
- 画面は canvas で実際の字形を測るので、CLI の幅は画面の結果とずれる。ずれは「得たい結果」で測って報告し、大きすぎれば未決の点の案に移る
- 文字が無い列は幅を変えない（`@view.fit_col_width` が None を返す）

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
pub fn estimate_px(text : String, weight : FontWeight) -> Double  // 見積もり。字ごとの幅の和（2026-12-16 に太さを足した）
pub fn fit_row_lines(cells : Array[(String, Bool, Double)], measure : (String) -> Double) -> Int32
```

- `estimate_px` は、字ごとに 3 つの組の幅を足す。全角（East Asian Width の W と F）は `font_px`、半角の数字と英字は Hiragino Sans 11px の代表値、空白と記号は狭い値。値は、画面の canvas でテスト用の文字列を測った結果から、測りを下回らないように決める（未決の点）
- 2026-12-16、PM と合わせた: ASCII とラテン文字の補助（U+00A0〜U+00FF。NBSP を含む）の表を、普通と太字の 2 つに分けた。1 つの表で 4 つの書体の一番広い値を取ると、太字の幅で数えて、普通の書体の英文を 1 割広く見積もり、64 ピクセルの列で画面の 5 行を 7 行と数えていた。セルの太さは `TextLayout::of` が書式のフォントと、太字にしうる条件付き書式の規則から決める（`LaidCell.weight`）。係数を掛ける案は取らない。太字と普通の比が字ごとに 1.0〜1.32 とばらつくので、決まり（画面より狭くしない）を守る係数は 1.0 になるため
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
- **提案の `fix` に、打つ引数の並び（`["format", "E:E", "--wrap"]`）を出し、エージェントがそれを打つ**: 新しい口が要らないが、直し 1 つが 1 回の書き込みと 1 つの版になり、途中で断られると半分だけ直ったブックが残る。固定を書く、斜体を外すのように今のコマンドに無い直しは、コマンドを 1 つずつ足すことになる。`xcel fix` で規則を名指し、サーバーが 1 つの版で当てる
- **規則ごとの設定のファイル（`.xcel-lint.json` のような）**: xcel には設定のファイルが無く、置き場とその読み方が増える。表の型の既定の組と CLI の引数で足りるかを、使ってから決める（未決の点）
- **規則ごとに表の範囲を探す**: 揃え、見出し、表の外の規則が、それぞれ塊の分け方と見出しの推し方を持つと、規則ごとに違う範囲を表と見る。`table_shapes` の 1 つに寄せる
- **規則の名前と単位を、CLI の引数の表と agent-guide に別々に書く**: 規則を足すたびに 3 か所を直し、どれかが抜けても型検査は通る。`CheckRule::spec` から `xcel rules` で出し、agent-guide の表はその出力と比べる検査を check.sh に足す

## 未決の点

- 2 行目からの 1 行の高さ。今の 14 ピクセル（画面の字の大きさ）のままにするか、シートの既定の行の高さ（`defaultRowHeight`。ブックの字に合わせて Excel が書く。15 や 18.75）を 1 行の高さにして Excel で切れないようにするか。推す案は後者で、画面の折り返しの描き方（`wrap_baseline`）も変わるので、画面の担当と合わせて決める。どちらの高さで Excel が切らずに見せるかは、テスト用のブックを Excel で開いて確かめる（pomesaka の手元の Excel が要る）
- `dyDescent` の付いた行を、xcel が中身に合わせた高さ（`Fitted`）として読んでよいか。MS-XLSX の文書どおりなら Excel には手で決めた高さで、xcel の読み方と食い違う。Excel が保存した行で確かめてから決める
- `estimate_px` の半角の字と記号の幅の値。画面の canvas でテスト用の文字列を測り、測りを下回らない値にする。実装の担当が測った表を PM に出す
- `LayoutLimits` の既定の値（30 字、2 行、1 行）。コーパスで件数を数えてから決める
- 幅の測り方の精度が足りないとき（画面とのずれが 1 文字分を超えるなど）に、フォントの字形の幅の表（よく使う日本語フォントの代表値）を持つか。得たい結果の測りの後に PM が決める
- 表の型をブックかシートに覚えさせるか。今は打つたびに `--profile` を渡す。人が読むシートと機械に渡すシートが 1 つのブックに混ざるときは、`--sheet` で分けて 2 回打つ。覚えさせるなら、置き場はコメントと同じ `<book>.xlsx.xcel.json` が候補（xlsx には書かない）
- 帳票（結合と罫線で組んだ日本の申請書の形）を 3 つめの型（`form`）にするか。コーパスと取引先のブックで `report` の件数を数えてから決める
- 表の形の推し方の閾値（空いた 1 行でつなぐか、題を何行まで見るか）。コーパスで、推した表の数とシートの数を比べて決める
- `xcel fix` の `before` から戻す口を CLI に足すか（今は画面のエージェントの変更の一覧から戻す）
- 段 B の列の規則（`leading-decimal-point` など）を、表の形（段 D）の前はシートの列で数える。D が入った後に表の本体の列へ絞ると、件数が変わる

## 実装の前に確かめること

- 基準のコミットから `main` が進んでいたら、「設計」で触れたファイル（src/view/read.mbt、src/view/formula_text.mbt、cmd/xcel/remote.mbt、web/resize.mbt、web/wrap.mbt、cmd/xcel-serve/size.mbt、src/core/style.mbt の縦の揃え、src/formula の FnSpec）の差分を確かめる。前提が変わっていたら、実装の前に報告する
- 「未決の点」が残っていたら、実装の前に聞く
- 設計と実際のコードが食い違っていたら、どちらかに合わせて進めず、食い違いを報告する

## 実装が終わったら

- `suggestions` の形、規則の名前と決まり、`col-width … fit` を docs/agent-guide.md に書く。xcel のスキル（dotclaude の skills/xcel/SKILL.md）の「書くとき」に、書いた後に `check` の `suggestions` を見る一行を足すよう PM に知らせる
- 規則の決まりの理由と採らなかった案（終了コードを変えない、warnings に混ぜない）は、`Suggestion` と `suggestions` の上のコメントに移す
- 移し終えたら、同じ変更の中でこのファイルを消す
