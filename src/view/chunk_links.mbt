///|
/// 塊のセルのリンクの行き先。画面が ⌘-クリックしたときに、待たずに開くために塊に載せる（返事を待ってから window.open すると、
/// ブラウザがポップアップとして止めることがある）。
/// 並びは、値のあるセルの 1 件ずつ（cell_link で決めた行き先。行、列の順）の後に、ハイパーリンクの部品の範囲を塊で
/// 切ったもの（値の無いセルの行き先）。セルの行き先は、そのセルを含む最初の件（link_at）。
/// 部品の範囲は各セルに広げずに範囲のまま載せるので、A1:XFD1048576 のような範囲でも件数は増えない。
/// parts は今のシートのハイパーリンクの部品（範囲, 行き先）、formula は HYPERLINK の式の行き先。
pub fn chunk_links(
  sheet : @core.Sheet,
  range : @core.Range,
  parts : Array[(@core.Range, String)],
  formula : (@core.CellRef) -> String?,
) -> Array[(@core.Range, String)] {
  let near = parts.filter(p => p.0.overlaps(range))
  let out = []
  for row in range.start.row..<=range.end.row {
    for col in range.start.col..<=range.end.col {
      let at : @core.CellRef = { row, col, }
      guard sheet.get(at) is Some(cell) else { continue }
      let part = near.search_by(p => p.0.contains(at)).map(i => near[i].1)
      let text = match cell.value {
        Text(t) => Some(t)
        _ => None
      }
      let f = if cell.formula is Some(_) { formula(at) } else { None }
      if cell_link(formula=f, part~, text~) is Some(link) {
        out.push((@core.Range::{ start: at, end: at, }, link))
      }
    }
  }
  for p in near {
    guard p.0.intersect(range) is Some(r) else { continue }
    out.push((r, p.1))
  }
  out
}

///|
/// links のうち、at を含む最初の件の行き先。
pub fn link_at(
  links : Array[(@core.Range, String)],
  at : @core.CellRef,
) -> String? {
  links.search_by(l => l.0.contains(at)).map(i => links[i].1)
}

///|
/// 塊の `links` の形。`[[行, 列, 終わりの行, 終わりの列, 行き先], …]`（0 から数える）。
pub fn links_json(links : Array[(@core.Range, String)]) -> Json {
  Json::array(
    links.map(l => {
      Json::array([
        Json::number(l.0.start.row.to_double()),
        Json::number(l.0.start.col.to_double()),
        Json::number(l.0.end.row.to_double()),
        Json::number(l.0.end.col.to_double()),
        Json::string(l.1),
      ])
    }),
  )
}

///|
/// links_json の形を読む。読めない件は飛ばす。
pub fn read_links(j : Json) -> Array[(@core.Range, String)] {
  guard j is Array(list) else { return [] }
  list.filter_map(x => {
    guard x
      is Array(
        [
          Number(r0, ..),
          Number(c0, ..),
          Number(r1, ..),
          Number(c1, ..),
          String(t),
        ],
      ) else {
      return None
    }
    let start : @core.CellRef = { row: r0.to_int(), col: c0.to_int(), }
    let end : @core.CellRef = { row: r1.to_int(), col: c1.to_int(), }
    Some((@core.Range::{ start, end, }, t))
  })
}
