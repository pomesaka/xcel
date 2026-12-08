///|
/// 範囲の移動（@core.RangeMove）を当てる前に、保存で書き戻せない移動かを確かめる。断るなら XlsxError。
/// 移動は記録せず、保存は開いたときの部品と今のモデルを比べて書く（セル、結合、規則、名前の定義の式）。
/// 比べで書けない、セルの位置を持つ部品が元か先の範囲に掛かれば、保存の後に位置が食い違うので断る。
/// - 元か先のシートの、ハイパーリンクの ref か、シートの直下の並べ替えの状態の ref が、元か先の範囲と重なる
/// - 元か先のシートが、行の編集で断る部品（lines.mbt の check_sheet_movable。改ページ、データテーブル、拡張、
///   色のスケールなどの式の閾値など）を持つ
/// - 元か先の範囲が、表、メモのセル、図のアンカーに掛かる（placed.mbt の Placed::overlap）
/// - 元の範囲に、解釈しない種類の条件付き書式（色のスケール、データバー、アイコン、上位など）が掛かる
/// - シートの外の部品（グラフ、ピボットのキャッシュ、表の計算列）か、ほかのシートの拡張が、元か先のシートを指す
/// 足したシート（開いたときに無かったシート）は部品が無く、保存で空の部品と比べるので確かめない。
/// Excel が切り取りと貼り付けで図を動かすかは確かめていない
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
  // 動いた部分は元の規則の写しを別の組にする。解釈しない種類の規則は、元の文字を 1 つの組にしか書き戻せない
  if wb.sheet(mv.from_sheet) is Some(src) {
    for cf in src.conditional_formats() {
      guard cf.ranges.iter().any(r => r.overlaps(mv.from)) else { continue }
      for rule in cf.rules {
        if rule.kind is Unsupported(t) {
          raise fail(
            self.parts.workbook,
            "a \{t} conditional format rule over the moved range cannot be written twice",
          )
        }
      }
    }
  }
  add(mv.from_sheet, mv.from)
  add(mv.to_sheet, mv.dest())
  for t in targets {
    let (part, name, ranges) = t
    let facts = self.part_facts(archive, part)
    // セルの位置を持つ部品の決まりは、行の編集と同じ（残してよい子の一覧、データテーブル、式の閾値、拡張）
    if facts.rows is Some(e) {
      raise e
    }
    // 表、メモ、図は書き直さないので、元か先の範囲に掛かれば断る
    if facts.placed is Ok(placed) {
      let lines = moves_of(history.lines, name)
      for r in ranges {
        if placed.overlap(name, lines[:], r) is Some(m) {
          raise fail(part, m.message())
        }
      }
    }
    // シートの直下の並べ替えの状態も、行の編集ではずらすが移動では動かさないので、元か先の範囲に掛かれば断る
    let lines = moves_of(history.lines, name)
    for opened in facts.sort_state_refs {
      guard map_range(lines, opened) is Some(r) else { continue }
      if ranges.iter().any(x => x.overlaps(r)) {
        raise fail(
          part,
          "the sort state at \{r.to_a1()} would not move with the cells",
        )
      }
    }
    // ハイパーリンクは行の編集ではずらすが、移動では動かさないので、元か先の範囲に掛かれば断る
    for r in facts.hyperlinks {
      if ranges.iter().any(x => x.overlaps(r)) {
        raise fail(
          part,
          "a hyperlink at \{r.to_a1()} would not move with the cells",
        )
      }
    }
  }
  let names = targets.map(t => t.1)
  self.check_outside(archive, names)
  // ほかのシートの拡張が、元か先のシートを指せば、その参照を書き換えられない
  for p in self.parts.sheets {
    guard p is Some(part) else { continue }
    for text in self.part_facts(archive, part).ext_lists {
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
