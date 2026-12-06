///|
/// GET /api/find?name=<シート>&q=…&in=values|formulas&case=1&whole=1。シートの中で条件に合うセルを、行の順に返す。
/// 決まりは @view.find_cells（CLI の xcel find と同じ）。保存していない書き込みも見える。
/// 画面の全部の置換が 1 回の /api/set で送れる数（@view.cell_write_limit）までを返し、超えたら truncated を真にする。
fn find_reply(
  state : State,
  sheet : @core.Sheet?,
  query : Map[String, String],
) -> (Int32, Json) {
  guard sheet is Some(sheet) else {
    return (404, error_json("シートが無い"))
  }
  let q = match @view.parse_find_query(k => query.get(k)) {
    Ok(q) => q
    Err(e) => return (400, error_json(e))
  }
  let (hits, truncated) = @view.find_cells(
    state.book,
    sheet,
    q,
    at => state.calc.is_spilled(sheet.name(), at),
    @view.cell_write_limit,
  )
  (
    200,
    {
      "hits": Json::array(hits.map(h => h.to_json())),
      "truncated": Json::boolean(truncated),
    },
  )
}
