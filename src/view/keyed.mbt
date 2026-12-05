///|
/// キーの欄の値で行を、見出しで欄を指したセルの番地。見出しの行の決め方と、キーと欄の見出しの探し方は table と同じ
/// （見出しの全体か、一意な最下段の見出し）。値は FlatValue::key_text（xcel table と diff --key が出す文字）で比べる。
/// 当たる行が無いか 2 つ以上あるとき、欄が複数の列にまたがるとき（どの列に書くかが決まらない）は Err。
pub fn locate_by_key(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  key~ : String,
  value~ : String,
  column~ : String,
  header? : HeaderRows,
) -> Result[@core.CellRef, String] {
  let t = match table(wb, sheet, header?, key~) {
    Ok(t) => t
    Err(e) => return Err(view_error_text(e))
  }
  let col = match key_index(t.columns, column, "") {
    Ok(i) => t.columns[i]
    Err(e) => return Err(view_error_text(e))
  }
  if col.spans() {
    return Err(
      "欄 \{col.header} は複数の列にまたがるので、どの列に書くかが決まらない。番地で書く",
    )
  }
  guard t.key is Some(key_header) else {
    return Err("キーの見出しが無い")
  }
  let hits = t.rows.filter(r => {
    r.cells.iter().any(c => c.0 == key_header && c.1.key_text() == value)
  })
  match hits {
    [r] => Ok({ row: r.row_index, col: col.from_col, })
    [] => Err("キー \{key_header}=\{value} の行が無い")
    _ =>
      Err(
        "キー \{key_header}=\{value} の行が \{hits.length()} つある（行 " +
        hits.map(r => (r.row_index + 1).to_string()).join("、") +
        "）。番地で書く",
      )
  }
}

///|
fn view_error_text(e : ViewError) -> String {
  match e {
    SheetNotFound(s, _) => "シートが無い: " + s
    KeyNotFound(k, _) => "見出しの行に \{k} が無い"
    AmbiguousKey(k, _, hits) =>
      "\{k} は複数の欄の見出しに当たる: " + hits.join("、")
    NoHeaderRow =>
      "見出しの行を決められない（シートにセルが無い）"
    BadHeaderRows(h) =>
      "見出しの段の指定が正しくない: \{h.first}:\{h.last}"
  }
}

///|
/// POST /api/set の本文の、キーで指したセル（`{"key": {"<キーの見出し>": "<値>"}, "column": "<見出し>", …}`）を
/// 番地（`"at"`）に直した本文。本文の `"header_rows": {"first", "last"}`（0 から数える）で見出しの段を指せる。
/// サーバーが書く直前に直すので、読んだ後に行がずれても、書くときの行に当たる。
/// キーで指したセルが無ければ、本文をそのまま返す。sheet が無いか読めないときも、そのまま返す（parse_set_body が断る）。
pub fn resolve_keyed_cells(
  wb : @core.Workbook,
  j : Json,
) -> Result[Json, String] {
  guard j is Object(o) && o.get("cells") is Some(Array(cells)) else {
    return Ok(j)
  }
  guard cells.iter().any(c => c is Object(co) && co.contains("key")) else {
    return Ok(j)
  }
  guard o.get("sheet") is Some(String(name)) && wb.sheet(name) is Some(sheet) else {
    return Ok(j)
  }
  let header : HeaderRows? = match o.get("header_rows") {
    None | Some(Null) => None
    Some(Object(h)) =>
      match (int_field(h, "first"), int_field(h, "last")) {
        (Some(first), Some(last)) => Some({ first, last, })
        _ =>
          return Err(
            "header_rows は {\"first\", \"last\"}（0 から数えた行）で書く",
          )
      }
    Some(_) =>
      return Err(
        "header_rows は {\"first\", \"last\"}（0 から数えた行）で書く",
      )
  }
  let out : Array[Json] = []
  for c in cells {
    guard c is Object(co) && co.get("key") is Some(k) else {
      out.push(c)
      continue
    }
    if co.contains("at") {
      return Err("at と key は一緒に書かない")
    }
    guard k is Object(ko) &&
      ko.to_array() is [(key, String(value))] &&
      co.get("column") is Some(String(column)) else {
      return Err(
        "key は {\"<キーの見出し>\": \"<値>\"}、column は書く欄の見出しで書く",
      )
    }
    let at = match locate_by_key(wb, sheet, key~, value~, column~, header?) {
      Ok(a) => a
      Err(m) => return Err(m)
    }
    let m : Map[String, Json] = Map([])
    for name, v in co {
      if name != "key" && name != "column" {
        m[name] = v
      }
    }
    m["at"] = Json::string(at.to_a1())
    out.push(Json::object(m))
  }
  let body : Map[String, Json] = Map([])
  for name, v in o {
    if name != "header_rows" {
      body[name] = v
    }
  }
  body["cells"] = Json::array(out)
  Ok(Json::object(body))
}
