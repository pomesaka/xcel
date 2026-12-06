///|
/// 差分のコマンド（diff）の出力（JSON）を組み立てる。ファイルの読み書きはしない。読むコマンドの出力は @view.answer にある。

///|
/// `xcel diff --key` の出力。
fn diff_keyed_json(
  a : @xlsx.Book,
  b : @xlsx.Book,
  sheet_name : String?,
  key : String,
  header : @view.HeaderRows?,
) -> Json raise UsageError {
  // シートを省けば a の最初のシート。b では同じ名前のシートを比べる。
  let name = (@view.sheet_named(a.workbook, sheet_name) catch {
    @view.ReadError(m) => raise UsageError(m)
  }).name()
  let d = match @view.diff_keyed(a.workbook, b.workbook, name, key, header?) {
    Ok(d) => d
    Err(e) => raise UsageError(e.message())
  }
  let keyed_row = (r : @view.KeyedRow) => {
    let obj : Map[String, Json] = {
      "key": Json::string(r.key),
      "row": @view.row_number_json(r.row_index),
      "cells": Json::object(
        Map::from_array(r.cells.map(c => (c.0, cell_view_json(Some(c.1))))),
      ),
    }
    @view.put_levels(obj, r.levels)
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
      "before_row": @view.row_number_json(r.before_row_index),
      "after_row": @view.row_number_json(r.after_row_index),
      "columns": Json::array(columns),
    })
  })
  let strings = (xs : Array[String]) => {
    Json::array(xs.map(x => Json::string(x)))
  }
  let rows = (xs : Array[Int32]) => Json::array(xs.map(@view.row_number_json))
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
    "end_row_before": opt_row_json(d.end_before),
    "end_row_after": opt_row_json(d.end_after),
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
fn opt_row_json(row : Int32?) -> Json {
  match row {
    Some(r) => @view.row_number_json(r)
    None => Json::null()
  }
}

///|
/// 差分の before と after。片方に無ければ null。
fn cell_view_json(v : @view.CellView?) -> Json {
  guard v is Some(v) else { return Json::null() }
  let obj : Map[String, Json] = Map([])
  v.put_fields(obj)
  Json::object(obj)
}
