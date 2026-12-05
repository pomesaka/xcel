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
      "hidden": Json::boolean(!(sheet.visibility() is Visible)),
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
fn read_json(
  book : @xlsx.Book,
  sheet_name : String?,
  range : String?,
) -> Json raise UsageError {
  let index = pick_sheet(book, sheet_name)
  let wb = book.workbook
  guard wb.sheet_at(index) is Some(sheet) else {
    raise UsageError("no sheet at \{index}")
  }
  let range = match range {
    None => None
    Some(s) =>
      match @core.Range::parse(s) {
        Some(r) => Some(r)
        None => raise UsageError("bad --range \{s}")
      }
  }
  let cells : Array[Json] = []
  for pair in sheet.cells() {
    let (at, cell) = pair
    if range is Some(r) && !r.contains(at) {
      continue
    }
    if cell.value is Empty &&
      cell.formula is None &&
      book.shared_formula(index, at) is None {
      continue
    }
    cells.push(cell_json(book, index, sheet, at, cell))
  }
  let merged = sheet
    .merges()
    .filter(m => {
      match range {
        None => true
        Some(r) => overlaps(m, r)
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
fn overlaps(a : @core.Range, b : @core.Range) -> Bool {
  a.start.row <= b.end.row &&
  b.start.row <= a.end.row &&
  a.start.col <= b.end.col &&
  b.start.col <= a.end.col
}

///|
fn cell_json(
  book : @xlsx.Book,
  index : Int32,
  sheet : @core.Sheet,
  at : @core.CellRef,
  cell : @core.Cell,
) -> Json {
  let wb = book.workbook
  let obj : Map[String, Json] = { "ref": Json::string(at.to_a1()) }
  let (value, kind) = match cell.value {
    Empty => (Json::null(), "empty")
    Number(x) => (Json::number(x), "number")
    Text(s) => (Json::string(s), "text")
    Bool(b) => (Json::boolean(b), "bool")
    Error(e) => (Json::string(e.to_excel()), "error")
  }
  obj["value"] = value
  obj["type"] = Json::string(kind)
  match wb.display(sheet, at) {
    Ok(d) => obj["text"] = Json::string(d.text)
    Err(Unsupported(m) | Invalid(m)) => obj["text_error"] = Json::string(m)
  }
  if cell.value is Number(x) &&
    wb.styles.num_fmt_of(cell.style) is Ok(nf) &&
    nf.temporal() is Some(DateValue) &&
    @core.serial_to_datetime(wb.to_1900_serial(x)) is Some(dt) {
    obj["date"] = Json::string(date_text(dt))
  }
  match cell.formula {
    Some(f) => {
      obj["formula"] = Json::string(f.text)
      if f.kind is Array(r) {
        obj["array"] = Json::string(r.to_a1())
      }
    }
    None =>
      if book.shared_formula(index, at) is Some(sf) {
        // 共有の式の基準でないセルで、式をずらせなかったもの。式の代わりに基準のセルを返す
        obj["shared_from"] = Json::string(sf.anchor.to_a1())
      }
  }
  Json::object(obj)
}

///|
/// `yyyy-mm-dd`。時刻があれば `yyyy-mm-ddThh:mm:ss`。
fn date_text(dt : @core.DateTime) -> String {
  let d = dt.date
  let date = "\{pad(d.year, 4)}-\{pad(d.month, 2)}-\{pad(d.day, 2)}"
  if dt.hour == 0 && dt.minute == 0 && dt.second == 0 {
    date
  } else {
    "\{date}T\{pad(dt.hour, 2)}:\{pad(dt.minute, 2)}:\{pad(dt.second, 2)}"
  }
}

///|
fn pad(n : Int32, width : Int32) -> String {
  n.to_string().pad_start(width, '0')
}
