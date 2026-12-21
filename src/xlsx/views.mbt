///|
/// 固定した行と列（`@core.Freeze`）を、最初の `<sheetView>` の `<pane>` に書く。model_rewrites の SheetViews が、
/// 開いたとき（行の編集を当て直した後）と今のシートで固定が違うときに呼ぶ。
/// sheetViews が無いシートには足す。part_edits が行の編集で書き直していれば、その文字から始める。
fn freeze_rewrite(
  part : String,
  layout : SheetSource,
  all : Array[TextEdit],
  freeze : @core.Freeze?,
) -> Unit raise XlsxError {
  let src = layout.src
  let top = layout.top(part)
  let p = layout.prefix
  match top.worksheet_child(SheetViews) {
    Some(i) => {
      let span = top.children[i].span
      let orig = take_child_text(src, all, span)
      all.push({
        start: span.start,
        end: span.end,
        text: freeze_views_text(part, orig, freeze, p),
      })
    }
    None => {
      guard freeze is Some(_) else { return }
      let at = worksheet_insert_at(part, top, SheetViews)
      all.push({
        start: at,
        end: at,
        text: freeze_views_text(part, None, freeze, p),
      })
    }
  }
}

///|
/// 固定を書いた `<sheetViews>` の文字。orig は元の文字（無ければ新しく書く）、p は部品の接頭辞。
/// 付けるか替えるとき: pane を作り直し（行は ySplit、列は xSplit、topLeftCell は固定の外の最初のセル、
/// activePane は行だけ bottomLeft、列だけ topRight、両方 bottomRight、state は frozen）、pane 属性を持つ selection を、
/// Excel が固定を付けたときと同じく activePane の selection 1 つ（activeCell と sqref は topLeftCell）に替える。
/// 分割（state="split"）の pane も置き換える。外すとき: pane と、pane 属性を持つ selection を消す。
/// どちらも、pane 属性の無い selection（左上の枠）は残し、sheetView の topLeftCell（左上の枠をスクロールした位置）は消す。
/// 残すと Excel は見えている行から固定するので、1 行目から数える rows と食い違う。
fn freeze_views_text(
  part : String,
  orig : String?,
  freeze : @core.Freeze?,
  p : String,
) -> String raise XlsxError {
  let e = match orig {
    Some(text) => element_of(part, text)
    None =>
      element_of(
        part,
        "<\{p}sheetViews><\{p}sheetView workbookViewId=\"0\"/></\{p}sheetViews>",
      )
  }
  // 子の接頭辞は、元の要素の名前に合わせる
  let p = prefix_of(e.name)
  let view = match child(e, "sheetView") {
    Some(v) => v
    None => {
      let v = element_of(part, "<\{p}sheetView workbookViewId=\"0\"/>")
      e.children.push(@xml.Node::element(v))
      v
    }
  }
  view.remove_attr("topLeftCell") |> ignore
  view.children.retain(n => {
    match n {
      Element(c) =>
        !(named(c, "pane") ||
        (named(c, "selection") && c.attr("pane") is Some(_)))
      _ => true
    }
  })
  if freeze is Some(f) {
    let tl = @core.CellRef::{ row: f.rows, col: f.cols, }.to_a1()
    let active = match (f.rows > 0, f.cols > 0) {
      (true, false) => "bottomLeft"
      (false, true) => "topRight"
      _ => "bottomRight"
    }
    let x = if f.cols > 0 { " xSplit=\"\{f.cols}\"" } else { "" }
    let y = if f.rows > 0 { " ySplit=\"\{f.rows}\"" } else { "" }
    let pane = element_of(
      part,
      "<\{p}pane\{x}\{y} topLeftCell=\"\{tl}\" activePane=\"\{active}\" state=\"frozen\"/>",
    )
    let selection = element_of(
      part,
      "<\{p}selection pane=\"\{active}\" activeCell=\"\{tl}\" sqref=\"\{tl}\"/>",
    )
    // スキーマの順（pane、selection、pivotSelection、extLst）。新しい selection は残した selection の前に置く
    view.children.insert(0, @xml.Node::element(pane))
    view.children.insert(1, @xml.Node::element(selection))
  }
  e.to_string()
}
