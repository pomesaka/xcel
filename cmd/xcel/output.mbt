///|
/// コマンドの出力（JSON）を組み立てる。ファイルの読み書きはしない。

///|
/// `xcel sheets` の出力。シートの一覧。
fn sheets_json(book : @xlsx.Book) -> Json {
  let wb = book.workbook
  let out : Array[Json] = []
  for i, sheet in wb.sheets() {
    let obj : Map[String, Json] = {
      "name": Json::string(sheet.name()),
      "index": Json::number(i.to_double()),
      "used_range": match sheet.used_range() {
        Some(r) => Json::string(r.to_a1())
        None => Json::null()
      },
      "kind": Json::string(kind_name(sheet.kind())),
      "visibility": Json::string(
        match sheet.visibility() {
          Visible => "visible"
          Hidden => "hidden"
          VeryHidden => "very_hidden"
        },
      ),
    }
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
fn kind_name(kind : @core.SheetKind) -> String {
  match kind {
    Worksheet => "worksheet"
    Chart => "chart"
    Dialog => "dialog"
    Macro => "macro"
    Other(name) => name
  }
}

///|
/// `--sheet` で指したシートの位置。省けば最初のシート。
fn pick_sheet(book : @xlsx.Book, name : String?) -> Int32 raise UsageError {
  let wb = book.workbook
  match name {
    None =>
      if wb.sheet_count() == 0 {
        raise UsageError("the book has no sheet")
      } else {
        0
      }
    Some(n) =>
      match wb.sheet_index(n) {
        Some(i) => i
        None => raise UsageError("no sheet named \{n}")
      }
  }
}

///|
/// `xcel read` の出力。範囲の中の、値か式を持つセルと、範囲に掛かる結合。
/// filled は、計算の結果を持たない式を計算して埋めたセル（シートの位置, セル）。
fn read_json(
  book : @xlsx.Book,
  filled : Map[(Int32, @core.CellRef), Bool],
  sheet_name : String?,
  range : @core.Range?,
  with_empty_formulas : Bool,
) -> Json raise UsageError {
  let index = pick_sheet(book, sheet_name)
  let wb = book.workbook
  guard wb.sheet_at(index) is Some(sheet) else {
    raise UsageError("no sheet at \{index}")
  }
  let cells : Array[Json] = []
  for pair in sheet.cells() {
    let (at, cell) = pair
    if range is Some(r) && !r.contains(at) {
      continue
    }
    let shared = book.shared_formula(index, at)
    let has_formula = cell.formula is Some(_) || shared is Some(_)
    // 式の結果が空の文字列のセルは、画面では空に見える。補助の列の式が並ぶと中身が埋もれるので、既定では出さない。
    if !with_empty_formulas && has_formula && cell.value is Text("") {
      continue
    }
    let obj : Map[String, Json] = { "ref": Json::string(at.to_a1()) }
    match @view.cell_view(wb, sheet, at) {
      Some(v) => {
        cell_fields(obj, v)
        obj["type"] = Json::string(value_type(v.value))
      }
      // 値が無く、式もずらせなかった共有の式のセル。下で shared_from を付ける
      None if shared is Some(_) => {
        obj["value"] = Json::null()
        obj["type"] = Json::string("empty")
        obj["text"] = Json::string("")
      }
      None => continue
    }
    if cell.formula is None && shared is Some(sf) {
      // 共有の式の基準でないセルで、式をずらせなかったもの。式の代わりに基準のセルを返す
      obj["shared_from"] = Json::string(sf.anchor.to_a1())
    }
    if filled.contains((index, at)) {
      obj["computed"] = Json::boolean(true)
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
  {
    "sheet": Json::string(sheet.name()),
    "cells": Json::array(cells),
    "merged": Json::array(merged),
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
/// セルの見え方の欄（value、text、text_error、formula、array、date）。read と diff の before/after が共有する。
fn cell_fields(obj : Map[String, Json], v : @view.CellView) -> Unit {
  obj["value"] = value_json(v.value)
  obj["text"] = Json::string(v.text)
  if v.format_error is Some(e) {
    obj["text_error"] = Json::string(e)
  }
  if v.formula is Some(f) {
    obj["formula"] = Json::string(f.text)
    match f.kind {
      Array(r) => obj["array"] = Json::string(r.to_a1())
      Spill(r) if r.start != r.end => obj["spill"] = Json::string(r.to_a1())
      _ => ()
    }
  }
  if v.date is Some(d) {
    obj["date"] = Json::string(d)
  }
}

///|
/// `--sheet` で指したシート。省けば最初のシート。
fn sheet_of(book : @xlsx.Book, name : String?) -> @core.Sheet raise UsageError {
  let index = pick_sheet(book, name)
  guard book.workbook.sheet_at(index) is Some(sheet) else {
    raise UsageError("no sheet at \{index}")
  }
  sheet
}

///|
fn view_error(e : @view.ViewError) -> UsageError {
  let in_book = (side : String) => {
    if side == "" {
      ""
    } else {
      " in book " + side
    }
  }
  match e {
    SheetNotFound(n, side) => UsageError("no sheet named \{n}\{in_book(side)}")
    KeyNotFound(k, side) => UsageError("no header \{k}\{in_book(side)}")
    AmbiguousKey(k, side, hits) =>
      UsageError(
        "--key \{k} matches several headers\{in_book(side)}: \{hits.join(", ")}",
      )
    NoHeaderRow => UsageError("no header row: the range has no cell")
    BadHeaderRows(h) =>
      UsageError("bad header rows \{h.first + 1}:\{h.last + 1}")
  }
}

///|
fn value_json(v : @core.Value) -> Json {
  match v {
    Empty => Json::null()
    Number(x) => Json::number(x)
    Text(s) => Json::string(s)
    Bool(b) => Json::boolean(b)
    Error(e) => Json::string(e.to_excel())
  }
}

///|
fn flat_json(f : @view.FlatValue) -> Json {
  match f {
    FlatNumber(x) => Json::number(x)
    FlatText(s) | FlatDate(s) => Json::string(s)
    FlatBool(b) => Json::boolean(b)
    FlatError(e) => Json::string(e.to_excel())
  }
}

///|
/// 差分の before と after。片方に無ければ null。
fn cell_view_json(v : @view.CellView?) -> Json {
  guard v is Some(v) else { return Json::null() }
  let obj : Map[String, Json] = Map([])
  cell_fields(obj, v)
  Json::object(obj)
}

///|
fn levels_json(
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
fn row_number(row : Int32) -> Json {
  Json::number((row + 1).to_double())
}

///|
/// `xcel table` の出力。
fn table_json(
  opened : (@xlsx.Book, Map[(Int32, @core.CellRef), Bool]),
  sheet_name : String?,
  header : @view.HeaderRows?,
  range : @core.Range?,
  key : String?,
) -> Json raise UsageError {
  let book = opened.0
  let sheet = sheet_of(book, sheet_name)
  let t = match @view.table(book.workbook, sheet, header?, range?, key?) {
    Ok(t) => t
    Err(e) => raise view_error(e)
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
      "row": row_number(r.row_index),
      "cells": Json::object(
        Map::from_array(r.cells.map(c => (c.0, flat_json(c.1)))),
      ),
    }
    levels_json(obj, r.levels)
    Json::object(obj)
  })
  {
    "sheet": Json::string(sheet.name()),
    "header_rows": [row_number(t.header.first), row_number(t.header.last)],
    "columns": Json::array(columns),
    "rows": Json::array(rows),
    "key": match t.key {
      Some(k) => Json::string(k)
      None => Json::null()
    },
    "end_row": opt_row(t.end),
  }
}

///|
fn opt_row(row : Int32?) -> Json {
  match row {
    Some(r) => row_number(r)
    None => Json::null()
  }
}

///|
/// 式を評価するための計算。保存された値を信じ、値の無い式と、時計を読む式とその下流だけを now で計算してブックに書く。
/// now は今の日付と時刻のシリアル値で、TODAY() はその整数部、NOW() はそのまま返す。
fn recalculated(book : @xlsx.Book, now : Double) -> @calc.Calc {
  recalculated_with_report(book, now).0
}

///|
/// recalculated と同じ。計算で値の入ったセルの知らせも返す。
fn recalculated_with_report(
  book : @xlsx.Book,
  now : Double,
) -> (@calc.Calc, @calc.Report) {
  let calc = @calc.Calc::new(book.workbook, today=now.floor().to_int(), now~)
  let report = calc.recalc_missing()
  (calc, report)
}

///|
/// `xcel check` の出力。`{"circular": @view.circular_json}` と、壊れたものを見つけたか。開いたときと同じく保存された値を信じて計算し
/// （recalc_missing）、その中で循環参照を見つける。
fn check_json(book : @xlsx.Book, now : Double) -> (Json, Bool) {
  let circular = recalculated(book, now).circular()
  (
    { "circular": @view.circular_json(circular.map(k => (k.sheet, k.at))) },
    !circular.is_empty(),
  )
}

///|
/// `xcel cf` の出力。
fn cf_json(
  book : @xlsx.Book,
  sheet_name : String?,
  range : @core.Range?,
  header_row : Int32?,
  rule : Int32?,
  now : Double,
) -> Json raise UsageError {
  let sheet = sheet_of(book, sheet_name)
  let wb = book.workbook
  // 見出しの値も計算し直した値で読むので、先に計算する。
  let calc = recalculated(book, now)
  let area = match range {
    Some(r) => Some(r)
    None => sheet.used_range()
  }
  let warnings = book.warnings().map(w => Json::string(w))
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
      @view.first_row_with_value(wb, sheet, {
        start: { row: 0, col: area.start.col, },
        end: area.end,
      })
  }
  let header = (col : Int32) => {
    match header_row {
      Some(row) => @view.header_value(wb, sheet, { row, col, })
      None => None
    }
  }
  let report = @core.cf_bars(
    sheet,
    wb.styles,
    area,
    calc.cf_evaluator(sheet.name()),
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
      "row": row_number(b.row),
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
      "first_row": row_number(b.rows[0]),
      "last_row": row_number(b.rows[b.rows.length() - 1]),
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
    "header_row": opt_row(header_row),
    "bands": Json::array(bands),
    "bars": Json::array(bars),
    "failures": Json::array(failures),
    "warnings": Json::array(warnings),
  }
}

///|
fn comparison_json(obj : Map[String, Json], c : @core.Comparison) -> Unit {
  let (op, fs) = match c {
    Between(a, b) => ("between", [a, b])
    NotBetween(a, b) => ("notBetween", [a, b])
    Equal(a) => ("equal", [a])
    NotEqual(a) => ("notEqual", [a])
    GreaterThan(a) => ("greaterThan", [a])
    GreaterThanOrEqual(a) => ("greaterThanOrEqual", [a])
    LessThan(a) => ("lessThan", [a])
    LessThanOrEqual(a) => ("lessThanOrEqual", [a])
  }
  obj["operator"] = Json::string(op)
  obj["formulas"] = Json::array(
    fs.map(f => Json::string(@view.display_formula(f))),
  )
}

///|
/// `xcel validations` の出力。
fn validations_json(
  book : @xlsx.Book,
  sheet_name : String?,
  now : Double,
) -> Json raise UsageError {
  let sheet = sheet_of(book, sheet_name)
  let rules = sheet.validations()
  let ev = if rules.length() > 0 {
    Some(recalculated(book, now).validation_evaluator(sheet.name()))
  } else {
    None
  }
  let out = rules.map(v => {
    let obj : Map[String, Json] = {
      "ranges": Json::array(v.ranges.map(r => Json::string(r.to_a1()))),
    }
    match v.kind {
      AnyValue => obj["type"] = Json::string("any")
      List(src) => {
        obj["type"] = Json::string("list")
        obj["source"] = Json::string(@view.display_formula(src))
      }
      Whole(c) => {
        obj["type"] = Json::string("whole")
        comparison_json(obj, c)
      }
      Decimal(c) => {
        obj["type"] = Json::string("decimal")
        comparison_json(obj, c)
      }
      Date(c) => {
        obj["type"] = Json::string("date")
        comparison_json(obj, c)
      }
      Time(c) => {
        obj["type"] = Json::string("time")
        comparison_json(obj, c)
      }
      TextLength(c) => {
        obj["type"] = Json::string("text_length")
        comparison_json(obj, c)
      }
      Custom(f) => {
        obj["type"] = Json::string("custom")
        obj["formula"] = Json::string(@view.display_formula(f))
      }
    }
    if ev is Some(ev) {
      match v.choices(ev) {
        Some(Ok(values)) => obj["choices"] = Json::array(values.map(value_json))
        Some(Err(reason)) => obj["choices_error"] = Json::string(reason)
        None => ()
      }
    }
    obj["allow_blank"] = Json::boolean(v.allow_blank)
    if v.prompt is Some(m) {
      obj["prompt"] = {
        "title": Json::string(m.title),
        "text": Json::string(m.text),
      }
    }
    if v.error is Some(m) {
      obj["error"] = {
        "title": Json::string(m.title),
        "text": Json::string(m.text),
      }
    }
    Json::object(obj)
  })
  { "sheet": Json::string(sheet.name()), "rules": Json::array(out) }
}

///|
/// `xcel diff --key` の出力。
fn diff_keyed_json(
  opened_a : (@xlsx.Book, Map[(Int32, @core.CellRef), Bool]),
  opened_b : (@xlsx.Book, Map[(Int32, @core.CellRef), Bool]),
  sheet_name : String?,
  key : String,
  header : @view.HeaderRows?,
) -> Json raise UsageError {
  let a = opened_a.0
  let b = opened_b.0
  // シートを省けば a の最初のシート。b では同じ名前のシートを比べる。
  let name = sheet_of(a, sheet_name).name()
  let d = match @view.diff_keyed(a.workbook, b.workbook, name, key, header?) {
    Ok(d) => d
    Err(e) => raise view_error(e)
  }
  let keyed_row = (r : @view.KeyedRow) => {
    let obj : Map[String, Json] = {
      "key": Json::string(r.key),
      "row": row_number(r.row_index),
      "cells": Json::object(
        Map::from_array(r.cells.map(c => (c.0, cell_view_json(Some(c.1))))),
      ),
    }
    levels_json(obj, r.levels)
    Json::object(obj)
  }
  let changed = d.changed.map(r => {
    let columns = r.columns.map(c => {
      let obj : Map[String, Json] = {
        "header": Json::string(c.header),
        "before": cell_view_json(c.before),
        "after": cell_view_json(c.after),
      }
      if c.before_level is Some(l) {
        obj["before_level"] = Json::number(l.to_double())
      }
      if c.after_level is Some(l) {
        obj["after_level"] = Json::number(l.to_double())
      }
      Json::object(obj)
    })
    Json::object({
      "key": Json::string(r.key),
      "before_row": row_number(r.before_row_index),
      "after_row": row_number(r.after_row_index),
      "columns": Json::array(columns),
    })
  })
  let strings = (xs : Array[String]) => {
    Json::array(xs.map(x => Json::string(x)))
  }
  let rows = (xs : Array[Int32]) => Json::array(xs.map(row_number))
  {
    "sheet": Json::string(name),
    "key": Json::string(d.key_before),
    "key_after": Json::string(d.key_after),
    "added": Json::array(d.added.map(keyed_row)),
    "removed": Json::array(d.removed.map(keyed_row)),
    "unmatched_before": Json::array(d.unmatched_before.map(keyed_row)),
    "unmatched_after": Json::array(d.unmatched_after.map(keyed_row)),
    "changed": Json::array(changed),
    "added_columns": strings(d.added_columns),
    "removed_columns": strings(d.removed_columns),
    "unkeyed_rows_before": rows(d.unkeyed_rows_before),
    "unkeyed_rows_after": rows(d.unkeyed_rows_after),
    "duplicate_keys": strings(d.duplicate_keys),
    "end_row_before": opt_row(d.end_before),
    "end_row_after": opt_row(d.end_after),
    "uncomputed_keys_before": rows(d.uncomputed_keys_before),
    "uncomputed_keys_after": rows(d.uncomputed_keys_after),
    "error_keys_before": rows(d.error_keys_before),
    "error_keys_after": rows(d.error_keys_after),
    "warnings": Json::array(uncomputed_warnings(d)),
  }
}

///|
/// `xcel diff`（キー無し）の出力。
fn diff_positional_json(a : @xlsx.Book, b : @xlsx.Book) -> Json {
  let d = @view.diff_positional(a.workbook, b.workbook)
  let cells = d.cells.map(c => {
    Json::object({
      "sheet": Json::string(c.sheet),
      "ref": Json::string(c.at.to_a1()),
      "before": cell_view_json(c.before),
      "after": cell_view_json(c.after),
    })
  })
  {
    "added_sheets": Json::array(d.added_sheets.map(x => Json::string(x))),
    "removed_sheets": Json::array(d.removed_sheets.map(x => Json::string(x))),
    "cells": Json::array(cells),
  }
}

///|
/// キーの欄が計算できない式かエラーの値の行があれば、本当に足した行と消した行と見分けるために警告する。
/// その行は unkeyed_rows に入り、added と removed に出ない。
fn uncomputed_warnings(d : @view.KeyedDiff) -> Array[Json] {
  let out = []
  let check = (side : String, uncomputed : Array[Int32], errors : Array[Int32]) => {
    let n = uncomputed.length() + errors.length()
    if n > 0 {
      out.push(
        Json::string(
          "book \{side}: the key is not usable in \{n} rows (\{uncomputed.length()} formulas without a value, \{errors.length()} error values); they are in unkeyed_rows_\{if side == "a" { "before" } else { "after" }}. Rows of book \{if side == "a" { "b" } else { "a" }} with no matching key are in unmatched_\{if side == "a" { "after" } else { "before" }}, not in \{if side == "a" { "added" } else { "removed" }}",
        ),
      )
    }
  }
  check("a", d.uncomputed_keys_before, d.error_keys_before)
  check("b", d.uncomputed_keys_after, d.error_keys_after)
  out
}

///|
/// `xcel table --as xwb` の出力。xwb の表の要素で、`xwb add <board> -` にそのまま渡せる。
fn xwb_table_json(
  book : @xlsx.Book,
  sheet_name : String?,
  header : @view.HeaderRows?,
  range : @core.Range?,
  key : String?,
) -> Json raise UsageError {
  let sheet = sheet_of(book, sheet_name)
  match @view.text_table(book.workbook, sheet, header?, range?, key?) {
    Ok(t) => t.to_xwb_json()
    Err(e) => raise view_error(e)
  }
}
