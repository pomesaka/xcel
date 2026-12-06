///|
/// 行の並べ替え（@core.RowOrder）を当てる前に、保存で書き戻せない並べ替えかを確かめる。断るなら XlsxError。
/// 並べ替えは記録せず、保存は開いたときの部品と今のモデルを比べて書く（範囲の移動と同じ）。
/// セルの位置を持ち、比べで書けない部品が並べ替えのシートにあれば、保存の後にセルと食い違うので断る。
/// - シートが、行の編集で断る部品（lines.mbt の check_sheet_movable。改ページ、データテーブル、拡張など）を持つ
/// - 範囲が、表、メモのセル、図のアンカーに掛かる（placed.mbt の Placed::overlap）
/// - ハイパーリンクの ref が並べる範囲と重なる（ハイパーリンクはセルと一緒に動かさない）
/// 範囲の外の式とシートの外の部品（グラフなど）は、並べ替えで参照を書き換えないので確かめない。
/// 足したシート（開いたときに無かったシート）は部品が無いので確かめない。
/// FIXME: オートフィルターの sortState は元の文字のまま書くので、その ref に掛かる並べ替えの後は、ファイルの sortState が
/// 並びと合わない。Excel がオートフィルターの中の並べ替えで sortState を書き直すかを、保存した XML で確かめていない
pub fn Book::check_sort(
  self : Book,
  order : @core.RowOrder,
) -> Unit raise XlsxError {
  let wb = self.workbook
  let history = sheet_history(self)
  guard wb.sheet_index(order.sheet) is Some(i) else {
    raise fail(self.parts.workbook, "no sheet \{order.sheet}")
  }
  guard history.origins[i] is Some(k) else { return }
  guard self.parts.sheets.get(k) is Some(Some(part)) else {
    raise fail(self.parts.workbook, "the sheet \{order.sheet} is a chart sheet")
  }
  let facts = self.part_facts(Overlay::new(self.zip), part)
  if facts.rows is Some(e) {
    raise e
  }
  // 表、メモ、図は書き直さないので、範囲に掛かれば断る
  if facts.placed is Ok(placed) {
    let name = self.parts.sheet_names[k].0
    let lines = moves_of(history.lines, name)
    if placed.overlap(name, lines[:], order.range) is Some(m) {
      raise fail(part, m.message())
    }
  }
  for r in facts.hyperlinks {
    if r.overlaps(order.range) {
      raise fail(
        part,
        "a hyperlink at \{r.to_a1()} would not move with the sorted cells",
      )
    }
  }
}
