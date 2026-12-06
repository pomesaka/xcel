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
  locate_in(t, value, column)
}

///|
/// 読んだ表の中で、キーの欄の値で行を、見出しで欄を指したセル。t は key を渡して読んだ表。
fn locate_in(
  t : Table,
  value : String,
  column : String,
) -> Result[@core.CellRef, String] {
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
/// キーで指したセルが無ければ、本文をそのまま返す。キーで指したセルがあってシートが無ければ Err。
/// 表は、キーの見出しごとに 1 回だけ読む。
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
  guard o.get("sheet") is Some(String(name)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard wb.sheet(name) is Some(sheet) else {
    return Err("シートが無い: " + name)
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
  let tables : Map[String, Table] = Map([])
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
    let t = match tables.get(key) {
      Some(t) => t
      None =>
        match table(wb, sheet, header?, key~) {
          Ok(t) => {
            tables[key] = t
            t
          }
          Err(e) => return Err(view_error_text(e))
        }
    }
    let at = match locate_in(t, value, column) {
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

///|
/// キーで指して 1 つのセルに書く本文（resolve_keyed_cells が読む形）。CLI の `set --key` が送る。
/// entry と num_fmt の書き方は SetBody::to_json と同じ。
pub fn keyed_set_json(
  sheet~ : String,
  key~ : String,
  value~ : String,
  column~ : String,
  entry~ : Entry,
  num_fmt~ : @core.NumFmtSpec?,
  header~ : HeaderRows?,
) -> Json {
  let cell : Map[String, Json] = Map([])
  let key_json : Map[String, Json] = Map([])
  key_json[key] = Json::string(value)
  cell["key"] = Json::object(key_json)
  cell["column"] = Json::string(column)
  if entry.to_json() is Object(e) {
    for k, v in e {
      cell[k] = v
    }
  }
  if num_fmt is Some(spec) {
    cell["num_fmt"] = spec.to_json()
  }
  let body : Map[String, Json] = Map([])
  body["sheet"] = Json::string(sheet)
  body["cells"] = Json::array([Json::object(cell)])
  if header is Some(h) {
    body["header_rows"] = {
      "first": Json::number(h.first.to_double()),
      "last": Json::number(h.last.to_double()),
    }
  }
  Json::object(body)
}
