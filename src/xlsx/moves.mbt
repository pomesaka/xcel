///|
/// 範囲の移動（@core.RangeMove）を当てる前に、保存で書き戻せない移動かを確かめる。断るなら XlsxError。
/// 移動は記録せず、保存は開いたときの部品と今のモデルを比べて書く（セル、結合、規則、名前の定義の式）。
/// 比べで書けない、セルの位置を持つ部品が元か先の範囲に掛かれば、保存の後に位置が食い違うので断る。
/// - 元か先のシートの、ハイパーリンクの ref が元か先の範囲と重なる
/// - 元か先のシートに、表（tableParts）、メモ（legacyDrawing）、データテーブル、拡張（x14 の規則とスパークライン）、
///   色のスケールなどの式の閾値（`<cfvo type="formula">`）がある
/// - シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）か、ほかのシートの拡張が、元か先のシートを指す
/// 足したシート（開いたときに無かったシート）は部品が無く、保存で空の部品と比べるので確かめない。
/// FIXME: 表とメモは、範囲が元と先に掛かるときだけ断れば足りる（表の ref とメモの位置を読めば）
pub fn Book::check_move(
  self : Book,
  mv : @core.RangeMove,
) -> Unit raise XlsxError {
  let wb = self.workbook
  let history = sheet_history(self)
  let archive = Overlay::new(self.zip)
  // (部品, 開いたときの名前, 確かめる範囲)
  let targets : Array[(String, String, Array[@core.Range])] = []
  let add = (sheet : String, r : @core.Range) => {
    guard wb.sheet_index(sheet) is Some(i) else {
      raise fail(self.parts.workbook, "no sheet \{sheet}")
    }
    guard history.origins[i] is Some(k) else { return }
    guard self.parts.sheets.get(k) is Some(Some(part)) else {
      raise fail(self.parts.workbook, "the sheet \{sheet} is a chart sheet")
    }
    match targets.search_by(t => t.0 == part) {
      Some(j) => targets[j].2.push(r)
      None => targets.push((part, self.parts.sheet_names[k].0, [r]))
    }
  }
  add(mv.from_sheet, mv.from)
  add(mv.to_sheet, mv.dest())
  for t in targets {
    let (part, _, ranges) = t
    let (_, src) = part_text(archive, part)
    let slice = (s : Span) => src.unsafe_substring(start=s.start, end=s.end)
    for c in top_level(part, src).children {
      let text = slice(c.span)
      match c.name {
        "tableParts" | "legacyDrawing" | "legacyDrawingHF" =>
          raise fail(
            part,
            "<\{c.name}> holds cell positions that a range move cannot move",
          )
        "sheetData" if text.contains("dataTable") =>
          raise fail(part, "a data table cannot be moved by a range move")
        "conditionalFormatting" if text.contains("type=\"formula\"") =>
          raise fail(
            part, "a formula threshold of a color scale, data bar or icon set cannot be moved by a range move",
          )
        "extLst" if text.contains("sqref") || text.contains("xm:f") =>
          raise fail(
            part, "the extension list (x14 rules or sparklines) holds cell positions that a range move cannot move",
          )
        "hyperlinks" =>
          for r in attr_refs(text) {
            if ranges.iter().any(x => x.overlaps(r)) {
              raise fail(
                part,
                "a hyperlink at \{r.to_a1()} would not move with the cells",
              )
            }
          }
        _ => ()
      }
    }
  }
  let names = targets.map(t => t.1)
  check_outside_names(archive, names)
  // ほかのシートの拡張が、元か先のシートを指せば、その参照を書き換えられない
  for p in self.parts.sheets {
    guard p is Some(part) else { continue }
    let (_, src) = part_text(archive, part)
    for c in top_level(part, src).children {
      guard c.name == "extLst" else { continue }
      let text = src.unsafe_substring(start=c.span.start, end=c.span.end)
      for n in names {
        if mentions_sheet(text, n) {
          raise fail(
            part, "an extension of a sheet refers to a sheet whose cells are moved",
          )
        }
      }
    }
  }
}

///|
/// 要素の文字の中の `ref="A1"` と `ref="A1:B2"` を全部読む。読めない ref は飛ばす。
fn attr_refs(text : String) -> Array[@core.Range] {
  let out = []
  let key = " ref=\""
  let mut rest = text[:]
  while rest.find(key) is Some(i) {
    rest = rest[i + key.length():]
    guard rest.find("\"") is Some(j) else { break }
    if @core.Range::parse(rest[:j]) is Some(r) {
      out.push(r)
    }
    rest = rest[j:]
  }
  out
}
