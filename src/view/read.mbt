///|
/// 読むコマンド（xcel sheets、read、table、cf、validations、find、check）の答え。CLI がファイルから読むときも、
/// xcel-serve が今の値（保存していない書き込みも入る）で答えるとき（POST /api/read）も、answer の 1 つを通す。
/// 出力の形は docs/agent-guide.md の「読む」にある。

///|
/// 読むコマンドの問い。CLI の引数を読んだもので、サーバーへはこの JSON（ReadQuery::to_json）を送る。
/// 行の番号は 0 から数える。--today は問いに入れない（サーバーは起動した日で計算するので、CLI が食い違いを断る）。
#derive(Eq, Debug)
pub(all) enum ReadQuery {
  Sheets
  /// with_format が真なら、各セルに書式（format_json）を足し、書式だけのセルも出す
  Read(
    sheet~ : String?,
    range~ : @core.Range?,
    with_empty_formulas~ : Bool,
    with_format~ : Bool,
  )
  /// xwb が真なら、xwb のボードに貼る表の要素（`--as xwb`）
  Table(
    sheet~ : String?,
    header~ : HeaderRows?,
    range~ : @core.Range?,
    key~ : String?,
    xwb~ : Bool,
  )
  Cf(
    sheet~ : String?,
    range~ : @core.Range?,
    header_row~ : Int32?,
    rule~ : Int32?,
  )
  /// `cf --rules`。規則そのものの一覧
  CfRules(sheet~ : String?)
  Validations(sheet~ : String?)
  /// sheet を省けば全部のシート
  Find(sheet~ : String?, query~ : FindQuery)
  /// シートの図（`xcel drawing`）。sheet を省けば図のあるシートの全部
  /// graph が真なら、構成図として読んだ形（`--as graph`。@drawing.SheetDrawing::graph）
  Drawing(sheet~ : String?, graph~ : Bool)
  /// 直さないと壊れたままのもの（循環参照、指す先の無い構造化参照）と、提案（options で選んだ規則）
  Check(options~ : CheckOptions)
}

///|
/// 答えをどこから読んだか。答えの "source" に出す。
#derive(Eq, Debug)
pub(all) enum ReadOrigin {
  /// 動いている xcel-serve の今の値。保存していない書き込みも入る
  Server
  /// ファイルの値
  File
}

///|
/// 答えを作るのに要るもの。src/view は src/calc と src/xlsx に依らないので、計算と xlsx の部品から引くものは関数で受け取る。
/// CLI はファイルを開いて計算した Calc から、サーバーは持っている Calc から組む。
pub(all) struct ReadSource {
  origin : ReadOrigin
  /// 読むブック。値を読む問い（sheets と cf --rules のほか）では、計算の結果の無い式と揮発性の式を先に計算して埋めてある
  book : @core.Workbook
  /// シートの名前から、条件付き書式の評価器（Calc::cf_evaluator）
  cf_evaluator : (String) -> @core.CfEvaluator
  /// シートの名前から、入力規則の評価器（Calc::validation_evaluator）
  validation_evaluator : (String) -> @core.ValidationEvaluator
  /// こぼれる式がこぼした先のセルか（Calc::is_spilled）
  is_spilled : (String, @core.CellRef) -> Bool
  /// 循環参照の式のセル（Calc::circular）
  circular : () -> Array[(String, @core.CellRef)]
  /// xcel が計算して値を変えたセルか（Calc::computed）。read の "computed"
  computed : (String, @core.CellRef) -> Bool
  /// シートの位置とセルから、そのセルが属する共有の式の基準のセル（xlsx の Book::shared_formula）。
  /// 式をずらせなかったセルに shared_from を付けるのに使う
  shared_anchor : (Int32, @core.CellRef) -> @core.CellRef?
  /// シートの拡張に x14 の規則があるか（xlsx の Book::rule_extensions）。読めなければ理由を raise する
  rule_extensions : (String) -> Bool raise
  /// ブックを開いたときの知らせ（cf の warnings）
  warnings : Array[String]
  /// シートの名前から、ハイパーリンクの部品の（範囲, 行き先）（xlsx の Book::hyperlinks）。read の "link"
  hyperlinks : (String) -> Array[(@core.Range, String)]
  /// シートの名前から、そのシートの図（xlsx の Book::drawing）。図の部品が無ければ None。読めなければ理由を raise する
  drawing : (String) -> @drawing.SheetDrawing? raise
  /// どのシートの図も使っていない xl/media の部品（xlsx の Book::unplaced_media）
  unplaced_media : () -> Array[String] raise
}

///|
/// 問いに答えられない（シートが無い、見出しが決まらない、ブックの部品が読めない）。CLI は終了コード 1、サーバーは 400 にする。
pub suberror ReadError {
  ReadError(String)
}

///|
/// 問いの答え。"source" は、答えが object のコマンドに付ける。sheets（配列）と table --as xwb（xwb の要素）は
/// 形が決まっているので付けない。
pub fn answer(query : ReadQuery, src : ReadSource) -> Json raise ReadError {
  let body = match query {
    Sheets => return sheets_json(src)
    Table(sheet~, header~, range~, key~, xwb=true) =>
      return xwb_table_json(src.book, sheet, header, range, key)
    Read(sheet~, range~, with_empty_formulas~, with_format~) =>
      read_json(src, sheet, range, with_empty_formulas, with_format)
    Table(sheet~, header~, range~, key~, xwb=false) =>
      table_json(src.book, sheet, header, range, key)
    Cf(sheet~, range~, header_row~, rule~) =>
      cf_json(src, sheet, range, header_row, rule)
    CfRules(sheet~) => cf_rules_json(src, sheet)
    Validations(sheet~) => validations_json(src, sheet)
    Find(sheet~, query~) => find_json(src, sheet, query)
    Drawing(sheet~, graph~) => drawing_json(src, sheet, graph)
    Check(options~) => {
      let o : Map[String, Json] = {
        "circular": circular_json((src.circular)()),
        "broken_refs": broken_refs_json(broken_refs(src.book)),
        "warnings": Json::array(src.warnings.map(w => Json::string(w))),
      }
      suggestions(src.book, options, hyperlinks=src.hyperlinks).put_json(o)
      Json::object(o)
    }
  }
  match body {
    Object(o) => {
      o["source"] = Json::string(
        match src.origin {
          Server => "server"
          File => "file"
        },
      )
      Json::object(o)
    }
    other => other
  }
}

///|
/// 答えが、終了コードを 1 にするものか（check が循環参照か、指す先の無い構造化参照を見つけた）。CLI は、サーバーの答えにもこれを当てる。
pub fn read_failed(query : ReadQuery, reply : Json) -> Bool {
  match (query, reply) {
    (Check(..), Object(o)) =>
      ["circular", "broken_refs"]
      .iter()
      .any(k => o.get(k) is Some(Array(list)) && list.length() > 0)
    _ => false
  }
}

///|
/// 問いが、セルの値（計算した値を含む）を読むか。読まない問い（sheets、cf --rules）では、CLI は計算をしない。
pub fn ReadQuery::reads_values(self : ReadQuery) -> Bool {
  !(self is (Sheets | CfRules(..) | Drawing(..)))
}

///|
/// サーバーへ送る本文。parse_read_query で読み戻すと同じ問いになる。行の番号は 0 から。
pub fn ReadQuery::to_json(self : ReadQuery) -> Json {
  let o : Map[String, Json] = Map([])
  let put = (k : String, v : String?) => {
    if v is Some(s) {
      o[k] = Json::string(s)
    }
  }
  let put_int = (k : String, v : Int32?) => {
    if v is Some(n) {
      o[k] = Json::number(n.to_double())
    }
  }
  let put_range = (r : @core.Range?) => put("range", r.map(r => r.to_a1()))
  let command = match self {
    Sheets => "sheets"
    Read(sheet~, range~, with_empty_formulas~, with_format~) => {
      put("sheet", sheet)
      put_range(range)
      o["with_empty_formulas"] = Json::boolean(with_empty_formulas)
      o["with_format"] = Json::boolean(with_format)
      "read"
    }
    Table(sheet~, header~, range~, key~, xwb~) => {
      put("sheet", sheet)
      if header is Some(h) {
        o["header_rows"] = [
          Json::number(h.first.to_double()),
          Json::number(h.last.to_double()),
        ]
      }
      put_range(range)
      put("key", key)
      o["xwb"] = Json::boolean(xwb)
      "table"
    }
    Cf(sheet~, range~, header_row~, rule~) => {
      put("sheet", sheet)
      put_range(range)
      put_int("header_row", header_row)
      put_int("rule", rule)
      "cf"
    }
    CfRules(sheet~) => {
      put("sheet", sheet)
      "cf_rules"
    }
    Validations(sheet~) => {
      put("sheet", sheet)
      "validations"
    }
    Drawing(sheet~, graph~) => {
      put("sheet", sheet)
      o["graph"] = Json::boolean(graph)
      "drawing"
    }
    Find(sheet~, query~) => {
      put("sheet", sheet)
      o["find"] = Json::object(
        Map::from_array(query.to_params().map(p => (p.0, Json::string(p.1)))),
      )
      "find"
    }
    Check(options~) => {
      options.put_json(o)
      "check"
    }
  }
  o["command"] = Json::string(command)
  Json::object(o)
}

///|
/// サーバーが受けた本文を読む。知らない command、型の違う欄、読めない範囲は Err（理由）。
pub fn parse_read_query(j : Json) -> Result[ReadQuery, String] {
  guard j is Object(o) else {
    return Err("本文が JSON の object でない")
  }
  let text = fn(k : String) -> Result[String?, String] {
    match o.get(k) {
      None | Some(Null) => Ok(None)
      Some(String(s)) => Ok(Some(s))
      Some(_) => Err("\{k} は文字")
    }
  }
  let int = fn(k : String) -> Result[Int32?, String] {
    match o.get(k) {
      None | Some(Null) => Ok(None)
      Some(Number(n, ..)) if n >= 0.0 && n == n.floor() && n < 2147483648.0 =>
        Ok(Some(n.to_int()))
      Some(_) => Err("\{k} は 0 以上の整数")
    }
  }
  let flag = fn(k : String) -> Result[Bool, String] {
    match o.get(k) {
      None | Some(Null) | Some(False) => Ok(false)
      Some(True) => Ok(true)
      Some(_) => Err("\{k} は真偽値")
    }
  }
  try {
    let sheet = text("sheet").or_fail()
    let range = match text("range").or_fail() {
      None => None
      Some(r) =>
        match @core.Range::parse(r) {
          Some(r) => Some(r)
          None => raise Failure("range の \{r} は範囲でない")
        }
    }
    let query : ReadQuery = match text("command").or_fail() {
      Some("sheets") => Sheets
      Some("read") =>
        Read(
          sheet~,
          range~,
          with_empty_formulas=flag("with_empty_formulas").or_fail(),
          with_format=flag("with_format").or_fail(),
        )
      Some("table") => {
        let header : HeaderRows? = match o.get("header_rows") {
          None | Some(Null) => None
          Some(Array([Number(a, ..), Number(b, ..)])) if a >= 0.0 &&
            a == a.floor() &&
            b >= a &&
            b == b.floor() &&
            b < 1048576.0 => Some({ first: a.to_int(), last: b.to_int(), })
          Some(_) =>
            raise Failure(
              "header_rows は 0 から数える行の番号 2 つ（始まり、終わり）",
            )
        }
        Table(
          sheet~,
          header~,
          range~,
          key=text("key").or_fail(),
          xwb=flag("xwb").or_fail(),
        )
      }
      Some("cf") =>
        Cf(
          sheet~,
          range~,
          header_row=int("header_row").or_fail(),
          rule=int("rule").or_fail(),
        )
      Some("cf_rules") => CfRules(sheet~)
      Some("validations") => Validations(sheet~)
      Some("drawing") => Drawing(sheet~, graph=flag("graph").or_fail())
      Some("find") => {
        guard o.get("find") is Some(Object(f)) else {
          raise Failure(
            "find に探す条件（q、in、case、whole）を渡す",
          )
        }
        let get = fn(k : String) -> String? {
          match f.get(k) {
            Some(String(s)) => Some(s)
            _ => None
          }
        }
        match parse_find_query(get) {
          Ok(q) => Find(sheet~, query=q)
          Err(e) => raise Failure(e)
        }
      }
      Some("check") =>
        match parse_check_options(o) {
          Ok(options) => Check(options~)
          Err(e) => raise Failure(e)
        }
      Some(c) => raise Failure("知らない command: \{c}")
      None => raise Failure("command が無い")
    }
    Ok(query)
  } catch {
    Failure(m) => Err(m)
  }
}

///|
/// Result を、Err なら Failure にして返す（parse_read_query の中だけで使う）。
fn[T] Result::or_fail(self : Result[T, String]) -> T raise Failure {
  match self {
    Ok(v) => v
    Err(m) => raise Failure(m)
  }
}

///|
/// `--sheet` で指したシートの位置。省けば最初のシート。
fn pick_sheet(wb : @core.Workbook, name : String?) -> Int32 raise ReadError {
  match name {
    None =>
      if wb.sheet_count() == 0 {
        raise ReadError("the book has no sheet")
      } else {
        0
      }
    Some(n) =>
      match wb.sheet_index(n) {
        Some(i) => i
        None => raise ReadError("no sheet named \{n}")
      }
  }
}

///|
/// `--sheet` で指したシート。省けば最初のシート。
pub fn sheet_named(
  wb : @core.Workbook,
  name : String?,
) -> @core.Sheet raise ReadError {
  let index = pick_sheet(wb, name)
  guard wb.sheet_at(index) is Some(sheet) else {
    raise ReadError("no sheet at \{index}")
  }
  sheet
}

///|
/// 表と差分の誤りを、CLI の誤りの文にする。side は差分のどちらのブックか（表では空）。
pub fn ViewError::message(self : ViewError) -> String {
  let in_book = (side : String) => {
    if side == "" {
      ""
    } else {
      " in book " + side
    }
  }
  match self {
    SheetNotFound(n, side) => "no sheet named \{n}\{in_book(side)}"
    KeyNotFound(k, side) => "no header \{k}\{in_book(side)}"
    AmbiguousKey(k, side, hits) =>
      "--key \{k} matches several headers\{in_book(side)}: \{hits.join(", ")}"
    NoHeaderRow => "no header row: the range has no cell"
    BadHeaderRows(h) => "bad header rows \{h.first + 1}:\{h.last + 1}"
  }
}

///|
/// `xcel sheets` の出力。シートの一覧。
fn sheets_json(src : ReadSource) -> Json {
  let wb = src.book
  let out : Array[Json] = []
  for i, sheet in wb.sheets() {
    let obj : Map[String, Json] = {
      "name": Json::string(sheet.name()),
      "index": Json::number(i.to_double()),
      "used_range": match sheet.used_range() {
        Some(r) => Json::string(r.to_a1())
        None => Json::null()
      },
      "kind": Json::string(
        match sheet.kind() {
          Worksheet => "worksheet"
          Chart => "chart"
          Dialog => "dialog"
          Macro => "macro"
          Other(name) => name
        },
      ),
      "visibility": Json::string(
        match sheet.visibility() {
          Visible => "visible"
          Hidden => "hidden"
          VeryHidden => "very_hidden"
        },
      ),
    }
    obj["drawing"] = drawing_counts_json(src, sheet.name())
    if sheet.freeze() is Some(f) {
      obj["freeze"] = {
        "rows": Json::number(f.rows.to_double()),
        "cols": Json::number(f.cols.to_double()),
      }
    }
    out.push(Json::object(obj))
  }
  Json::array(out)
}

///|
/// `xcel read` の出力。範囲の中の、値か式を持つセルと、範囲に掛かる結合。
fn read_json(
  src : ReadSource,
  sheet_name : String?,
  range : @core.Range?,
  with_empty_formulas : Bool,
  with_format : Bool,
) -> Json raise ReadError {
  let wb = src.book
  let index = pick_sheet(wb, sheet_name)
  guard wb.sheet_at(index) is Some(sheet) else {
    raise ReadError("no sheet at \{index}")
  }
  let cells : Array[Json] = []
  // ハイパーリンクの部品の行き先だけを出す。値の文字から導くリンクは、値を読めば分かるので出さない
  let links = (src.hyperlinks)(sheet.name())
  for pair in sheet.cells() {
    let (at, cell) = pair
    if range is Some(r) && !r.contains(at) {
      continue
    }
    // 共有の式の組は、式をずらせなかったセル（式が無い）にだけ引く
    let shared = if cell.formula is None {
      (src.shared_anchor)(index, at)
    } else {
      None
    }
    let has_formula = cell.formula is Some(_) || shared is Some(_)
    // 式の結果が空の文字列のセルは、画面では空に見える。補助の列の式が並ぶと中身が埋もれるので、既定では出さない。
    if !with_empty_formulas && has_formula && cell.value is Text("") {
      continue
    }
    let obj : Map[String, Json] = { "ref": Json::string(at.to_a1()) }
    // format_json の見ない項目（フォントの大きさ、名前）だけが違う書式は、書式だけのセルとして出さない
    let format = if with_format { format_json(wb, cell.style) } else { None }
    match cell_view(wb, sheet, at) {
      Some(v) => {
        v.put_fields(obj)
        obj["type"] = Json::string(value_type(v.value))
      }
      // 値が無く、式もずらせなかった共有の式のセル（下で shared_from を付ける）と、--with-format の書式だけのセル
      None if shared is Some(_) || format is Some(_) => {
        obj["value"] = Json::null()
        obj["type"] = Json::string("empty")
        obj["text"] = Json::string("")
      }
      None => continue
    }
    if shared is Some(anchor) {
      // 共有の式の基準でないセルで、式をずらせなかったもの。式の代わりに基準のセルを返す
      obj["shared_from"] = Json::string(anchor.to_a1())
    }
    if !(cell.value is Empty) && (src.computed)(sheet.name(), at) {
      obj["computed"] = Json::boolean(true)
    }
    if link_at(links, at) is Some(l) {
      obj["link"] = Json::string(l)
    }
    if format is Some(f) {
      obj["format"] = f
    }
    cells.push(Json::object(obj))
  }
  let merged = sheet
    .merges()
    .filter(m => {
      match range {
        None => true
        Some(r) => m.overlaps(r)
      }
    })
    .map(m => Json::string(m.to_a1()))
  let lines = (axis : @core.Axis) => {
    Json::array(
      hidden_lines(sheet, axis, within?=range).map(t => Json::string(t)),
    )
  }
  {
    "sheet": Json::string(sheet.name()),
    "cells": Json::array(cells),
    "merged": Json::array(merged),
    "hidden_rows": lines(Rows),
    "hidden_cols": lines(Cols),
    "filter": filter_or_null(sheet),
    "notes": notes_json(sheet, range?),
  }
}

///|
fn value_type(v : @core.Value) -> String {
  match v {
    Empty => "empty"
    Number(_) => "number"
    Text(_) => "text"
    Bool(_) => "bool"
    Error(_) => "error"
  }
}

///|
/// セルの見え方の欄（value、text、text_error、formula、array、spill、google、date）を obj に入れる。
/// read のセルと、diff の before と after が共有する。
pub fn CellView::put_fields(self : CellView, obj : Map[String, Json]) -> Unit {
  obj["value"] = value_json(self.value)
  obj["text"] = Json::string(self.text)
  if self.format_error is Some(e) {
    obj["text_error"] = Json::string(e)
  }
  if self.formula is Some(f) {
    obj["formula"] = Json::string(f.text)
    match f.kind {
      Array(r) => obj["array"] = Json::string(r.to_a1())
      Spill(r) if r.start != r.end => obj["spill"] = Json::string(r.to_a1())
      _ => ()
    }
    if google_original(f.text) is Some(g) {
      obj["google"] = g.to_json()
    }
  }
  if self.date is Some(d) {
    obj["date"] = Json::string(d)
  }
}

///|
/// 1 から数える行の番号。
pub fn row_number_json(row : Int32) -> Json {
  Json::number((row + 1).to_double())
}

///|
/// 複数の列にまたがる欄の、値を取った列の位置（table の行と diff の行の levels）。無ければ入れない。
pub fn put_levels(
  obj : Map[String, Json],
  levels : Array[(String, Int32)],
) -> Unit {
  if levels.length() > 0 {
    obj["levels"] = Json::object(
      Map::from_array(levels.map(l => (l.0, Json::number(l.1.to_double())))),
    )
  }
}

///|
fn opt_row_json(row : Int32?) -> Json {
  match row {
    Some(r) => row_number_json(r)
    None => Json::null()
  }
}

///|
fn flat_json(f : FlatValue) -> Json {
  match f {
    FlatNumber(x) => Json::number(x)
    FlatText(s) | FlatDate(s) => Json::string(s)
    FlatBool(b) => Json::boolean(b)
    FlatError(e) => Json::string(e.to_excel())
  }
}

///|
/// シートのオートフィルター（filter_to_json の形）。無ければ null。
fn filter_or_null(sheet : @core.Sheet) -> Json {
  match sheet.auto_filter() {
    Some(f) => filter_to_json(f)
    None => Json::null()
  }
}

///|
/// `xcel table` の出力。
fn table_json(
  wb : @core.Workbook,
  sheet_name : String?,
  header : HeaderRows?,
  range : @core.Range?,
  key : String?,
) -> Json raise ReadError {
  let sheet = sheet_named(wb, sheet_name)
  let t = match table(wb, sheet, header?, range?, key?) {
    Ok(t) => t
    Err(e) => raise ReadError(e.message())
  }
  let columns = t.columns.map(c => {
    let obj : Map[String, Json] = {
      "header": Json::string(c.header),
      "col": Json::string(@core.col_to_letters(c.from_col)),
    }
    if c.spans() {
      obj["to_col"] = Json::string(@core.col_to_letters(c.to_col))
    }
    Json::object(obj)
  })
  let rows = t.rows.map(r => {
    let obj : Map[String, Json] = {
      "row": row_number_json(r.row_index),
      "cells": Json::object(
        Map::from_array(r.cells.map(c => (c.0, flat_json(c.1)))),
      ),
    }
    put_levels(obj, r.levels)
    // 隠れた行も返し、印を付ける（オートフィルターで絞った表でも、行の数は変わらない）
    if sheet.row_hidden(r.row_index) {
      obj["hidden"] = Json::boolean(true)
    }
    Json::object(obj)
  })
  {
    "sheet": Json::string(sheet.name()),
    "header_rows": [
      row_number_json(t.header.first),
      row_number_json(t.header.last),
    ],
    "columns": Json::array(columns),
    "rows": Json::array(rows),
    "key": match t.key {
      Some(k) => Json::string(k)
      None => Json::null()
    },
    "end_row": opt_row_json(t.end),
    "filter": filter_or_null(sheet),
  }
}

///|
/// `xcel table --as xwb` の出力。xwb の表の要素で、`xwb add <board> -` にそのまま渡せる。
fn xwb_table_json(
  wb : @core.Workbook,
  sheet_name : String?,
  header : HeaderRows?,
  range : @core.Range?,
  key : String?,
) -> Json raise ReadError {
  let sheet = sheet_named(wb, sheet_name)
  match text_table(wb, sheet, header?, range?, key?) {
    Ok(t) => t.to_xwb_json()
    Err(e) => raise ReadError(e.message())
  }
}

///|
/// `xcel cf` の出力。
fn cf_json(
  src : ReadSource,
  sheet_name : String?,
  range : @core.Range?,
  header_row : Int32?,
  rule : Int32?,
) -> Json raise ReadError {
  let wb = src.book
  let sheet = sheet_named(wb, sheet_name)
  let area = match range {
    Some(r) => Some(r)
    None => sheet.used_range()
  }
  let warnings = src.warnings.map(w => Json::string(w))
  guard area is Some(area) else {
    return {
      "sheet": Json::string(sheet.name()),
      "header_row": Json::null(),
      "bands": Json::array([]),
      "bars": Json::array([]),
      "failures": Json::array([]),
      "warnings": Json::array(warnings),
    }
  }
  // 見出しの行を省けば、範囲の列で、シートの上から最初に値のある行。ガントの棒の範囲だけを
  // 渡しても、その上の日付の行を見出しにする。
  let header_row = match header_row {
    Some(h) => Some(h)
    None =>
      first_row_with_value(wb, sheet, {
        start: { row: 0, col: area.start.col, },
        end: area.end,
      })
  }
  let header = (col : Int32) => {
    match header_row {
      Some(row) => header_value(wb, sheet, { row, col, })
      None => None
    }
  }
  let report = @core.cf_bars(
    sheet,
    wb.styles,
    area,
    (src.cf_evaluator)(sheet.name()),
    wb.styles.colors(),
    header,
  )
  let picked = match rule {
    Some(p) => report.bars.filter(b => b.priority == p)
    None => report.bars
  }
  let (bars, bands) = @core.fold_bands(picked, report.rule_rows)
  let opt = (s : String?) => {
    match s {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  let bars = bars.map(b => {
    Json::object({
      "row": row_number_json(b.row),
      "from": Json::string(b.from.to_a1()),
      "to": Json::string(b.to.to_a1()),
      "from_header": opt(b.from_header),
      "to_header": opt(b.to_header),
      "fill": Json::string(b.fill),
      "rule": Json::number(b.priority.to_double()),
    })
  })
  let bands = bands.map(b => {
    Json::object({
      "rule": Json::number(b.priority.to_double()),
      "from_col": Json::string(@core.col_to_letters(b.from_col)),
      "to_col": Json::string(@core.col_to_letters(b.to_col)),
      "from_header": opt(b.from_header),
      "to_header": opt(b.to_header),
      "fill": Json::string(b.fill),
      "first_row": row_number_json(b.rows[0]),
      "last_row": row_number_json(b.rows[b.rows.length() - 1]),
      "row_count": Json::number(b.rows.length().to_double()),
    })
  })
  let failures = report.failures.map(f => {
    Json::object({
      "rule": Json::number(f.0.to_double()),
      "ref": Json::string(f.1.to_a1()),
      "reason": Json::string(f.2),
    })
  })
  {
    "sheet": Json::string(sheet.name()),
    "header_row": opt_row_json(header_row),
    "bands": Json::array(bands),
    "bars": Json::array(bars),
    "failures": Json::array(failures),
    "warnings": Json::array(warnings),
  }
}

///|
/// `xcel validations` の出力。各規則は validation_json の形（書く形と同じ）。
fn validations_json(
  src : ReadSource,
  sheet_name : String?,
) -> Json raise ReadError {
  let sheet = sheet_named(src.book, sheet_name)
  let rules = sheet.validations()
  let out = if rules.length() > 0 {
    let ev = (src.validation_evaluator)(sheet.name())
    rules.mapi((i, v) => validation_json(v, i, ev~))
  } else {
    []
  }
  { "sheet": Json::string(sheet.name()), "rules": Json::array(out) }
}

///|
/// `xcel cf --rules` の出力。各規則は cf_rule_json の形（書く形と同じ）で、priority の順。
fn cf_rules_json(
  src : ReadSource,
  sheet_name : String?,
) -> Json raise ReadError {
  let sheet = sheet_named(src.book, sheet_name)
  let x14 = (src.rule_extensions)(sheet.name()) catch {
    e =>
      raise ReadError(
        "could not read the extensions of sheet \{sheet.name()}: \{e}",
      )
  }
  {
    "sheet": Json::string(sheet.name()),
    "x14": Json::boolean(x14),
    "rules": Json::array(
      sheet.cf_rules().map(e => cf_rule_json(e, src.book.styles)),
    ),
  }
}

///|
/// `xcel find` の出力。決まりは find_cells（GET /api/find と同じ）。シートの順、シートの中は行の順に、
/// 全部で cell_write_limit 件まで。
fn find_json(
  src : ReadSource,
  sheet_name : String?,
  query : FindQuery,
) -> Json raise ReadError {
  let sheets = match sheet_name {
    Some(_) => [sheet_named(src.book, sheet_name)]
    None => src.book.sheets()
  }
  let out : Array[Json] = []
  let mut truncated = false
  for sheet in sheets {
    let (hits, more) = find_cells(
      src.book,
      sheet,
      query,
      at => (src.is_spilled)(sheet.name(), at),
      cell_write_limit - out.length(),
    )
    for h in hits {
      // 1 件の形は GET /api/find と同じ（FindHit::to_json）に、シートの名前を足す
      match h.to_json() {
        Object(o) => {
          o["sheet"] = Json::string(sheet.name())
          out.push(Json::object(o))
        }
        other => out.push(other)
      }
    }
    if more {
      truncated = true
      break
    }
  }
  { "hits": Json::array(out), "truncated": Json::boolean(truncated) }
}
