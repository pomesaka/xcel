///|
/// 定義された名前（workbook.xml の definedNames）の書き戻し。行の編集とシートの編集でずれた式と localSheetId を書き直し、消えた名前を外す。

///|
/// 行の編集を当てた定義された名前を、workbook.xml に書く。変わった名前の式だけを書き換える。
/// 名前は definedName の要素の順に読んだので（Book::open）、同じ順で対応する。
fn save_defined_names(
  archive : Overlay,
  part : String,
  before : Array[@core.DefinedName],
  after : Array[(Int32, @core.DefinedName)],
) -> Unit raise XlsxError {
  let (bom, src) = part_text(archive, part)
  let top = top_level(part, src)
  guard top.children.search_by(c => c.name == "definedNames") is Some(i) else {
    raise fail(part, "no definedNames")
  }
  let span = top.children[i].span
  if after.is_empty() {
    put_text(
      archive,
      part,
      bom,
      apply_edits(src, [{ start: span.start, end: span.end, text: "", }]),
    )
    return
  }
  let e = element_of(part, src.slice(span.start, span.end))
  let removed : Array[@xml.Element] = []
  for k, d in children(e, "definedName").to_array() {
    guard before.get(k) is Some(b) else { break }
    match after.search_by(p => p.0 == k) {
      Some(j) => {
        let a = after[j].1
        set_formulas_self(part, d, b.formula, a.formula)
        if a.local_sheet != b.local_sheet && a.local_sheet is Some(n) {
          set_attr(part, d, "localSheetId", n.to_string())
        }
      }
      // 消したシートだけの名前
      None => removed.push(d)
    }
  }
  e.children.retain(n => {
    !(n is Element(x) && removed.iter().any(r => physical_equal(r, x)))
  })
  put_text(
    archive,
    part,
    bom,
    apply_edits(src, [
      { start: span.start, end: span.end, text: e.to_string(), },
    ]),
  )
}

///|
/// 要素の文字を before から after に置き換える。同じなら触らない。
fn set_formulas_self(
  part : String,
  e : @xml.Element,
  before : String,
  after : String,
) -> Unit raise XlsxError {
  if before == after {
    return
  }
  e.children.clear()
  e.children.push(
    @xml.Node::text(
      @xml.Text::of(after) catch {
        err => raise fail(part, "cannot write a defined name: \{err}")
      },
    ),
  )
}
