///|
/// 循環参照のセルの一覧の JSON。`[{"sheet": 名前, "at": "A1"}, ...]`。サーバーの返事と `xcel check` が同じ形で出す。
/// cells はシートの順、行、列の順に並べて渡す。
pub fn circular_json(cells : Array[(String, @core.CellRef)]) -> Json {
  Json::array(
    cells.map(c => {
      "sheet": Json::string(c.0),
      "at": Json::string(c.1.to_a1()),
    }),
  )
}
