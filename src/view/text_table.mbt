///|
/// 表示の文字で読んだ表。xwb のボードに表として貼る（`xcel table --as xwb`、`GET /api/table`）。
/// 見出しと行の読み方は table と同じで、値の代わりに画面に出る文字を持つ。
#derive(Eq, Debug)
pub(all) struct TextTable {
  /// 欄の見出し（table の columns の header と同じ）。
  head : Array[String]
  /// 行ごとに、欄と同じ数の文字。空のセルは ""。すべて空の行は入れない。
  rows : Array[Array[String]]
}

///|
/// 複数の列にまたがる欄（WBS の階層の列）で、値を取った列の位置だけ、文字の前に置く字下げ。
let level_indent = "\u{3000}"

///|
/// シートを見出し付きの表として、表示の文字で読む。引数と断る場合は table と同じ。
/// セルは text（表示の形式を当てた文字）。複数の列にまたがる欄は、level の数だけ全角の空白で字下げする。
pub fn text_table(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  header? : HeaderRows,
  range? : @core.Range,
  key? : String,
) -> Result[TextTable, ViewError] {
  let (g, _) = match keyed_grid(wb, sheet, header, range, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let rows = g.rows.map(r => {
    r.1.map(c => {
      match c {
        None => ""
        Some(fc) => {
          let b = StringBuilder::new()
          for _ in 0..<fc.level {
            b.write_string(level_indent)
          }
          b.write_string(fc.view.text)
          b.to_string()
        }
      }
    })
  })
  Ok({ head: g.columns.map(c => c.header), rows, })
}

///|
/// xwb の表の要素（`{"type": "table", "head", "rows"}`）。`xwb add` にそのまま渡せる形で、ほかの項目は持たない。
pub fn TextTable::to_xwb_json(self : TextTable) -> Json {
  {
    "type": "table",
    "head": Json::array(self.head.map(Json::string)),
    "rows": Json::array(self.rows.map(r => Json::array(r.map(Json::string)))),
  }
}
