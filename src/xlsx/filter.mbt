///|
/// オートフィルターの条件（`<filterColumn>`）の読み書き。
/// 読むのは `<filters>`（値の一覧。dateGroupItem を含めば解釈しない）と `<customFilters>`。ほかの条件は
/// @core.FilterCriterion::Kept に子の XML のまま持ち、保存で元の文字のまま書き戻す。

///|
/// `<autoFilter>` の子の `<filterColumn>` の条件。col の順に並べる。
fn filter_columns(
  part : String,
  e : @xml.Element,
) -> Array[@core.FilterColumn] raise XlsxError {
  let out : Array[@core.FilterColumn] = []
  for fc in children(e, "filterColumn") {
    guard attr_int(part, fc, "colId") is Some(col) else {
      raise fail(part, "filterColumn without colId")
    }
    out.push({ col, criterion: filter_criterion(fc), })
  }
  out.sort_by((a, b) => a.col.compare(b.col))
  out
}

///|
fn xml_true(v : String?) -> Bool {
  v is Some("1" | "true")
}

///|
/// `<filterColumn>` の条件。解釈できなければ Kept（子の XML をそのまま）。
fn filter_criterion(fc : @xml.Element) -> @core.FilterCriterion {
  let kept = @core.FilterCriterion::Kept(inner_xml(fc))
  let elems = fc.elements().collect()
  guard elems.length() == 1 else { return kept }
  let c = elems[0]
  match local_name(c.name).to_owned() {
    "filters" => {
      let values = []
      for f in c.elements() {
        guard local_name(f.name) == "filter" && f.attr("val") is Some(v) else {
          // dateGroupItem など
          return kept
        }
        values.push(v)
      }
      Values(values~, blank=xml_true(c.attr("blank")))
    }
    "customFilters" => {
      let conds : Array[@core.FilterCond] = []
      for f in c.elements() {
        guard local_name(f.name) == "customFilter" else { return kept }
        let op = match f.attr("operator") {
          None => Some(@core.CmpOp::Eq)
          Some(name) => @core.CmpOp::parse(name)
        }
        guard op is Some(op) else { return kept }
        conds.push({ op, value: f.attr("val").unwrap_or(""), })
      }
      guard conds.length() is (1 | 2) else { return kept }
      Custom(all=xml_true(c.attr("and")), conds~)
    }
    _ => kept
  }
}

///|
/// 要素の子の XML の文字（開始タグと終了タグを除く）。
fn inner_xml(e : @xml.Element) -> String {
  let w = @xml.Element::new("w") catch { _ => panic() }
  w.children.append(e.children)
  let t = w.to_string()
  if t.has_prefix("<w>") && t.has_suffix("</w>") {
    t.unsafe_substring(start=3, end=t.length() - 4)
  } else {
    ""
  }
}

///|
/// 条件を書いた `<filterColumn>` の子の文字。p は名前空間の接頭辞（`x:` か空）。
fn criterion_text(
  part : String,
  c : @core.FilterCriterion,
  p : String,
) -> String raise XlsxError {
  let esc = v => {
    @xml.escape_attr(v, Double) catch {
      e => raise fail(part, "cannot write filter value: \{e}")
    }
  }
  match c {
    Kept(xml) => xml
    Values(values~, blank~) => {
      let attrs = if blank { " blank=\"1\"" } else { "" }
      if values.is_empty() {
        "<\{p}filters\{attrs}/>"
      } else {
        let items = values.map(v => "<\{p}filter val=\"\{esc(v)}\"/>").join("")
        "<\{p}filters\{attrs}>\{items}</\{p}filters>"
      }
    }
    Custom(all~, conds~) => {
      let attrs = if all { " and=\"1\"" } else { "" }
      let items = conds
        .map(c => {
          let op = if c.op is Eq { "" } else { " operator=\"\{c.op.name()}\"" }
          "<\{p}customFilter\{op} val=\"\{esc(c.value)}\"/>"
        })
        .join("")
      "<\{p}customFilters\{attrs}>\{items}</\{p}customFilters>"
    }
  }
}

///|
/// CT_Worksheet で autoFilter より後に来る子。autoFilter が無いシートでは、この最初の子の前に足す。
let after_auto_filter : Array[String] = [
  "sortState", "dataConsolidate", "customSheetViews", "mergeCells", "phoneticPr",
  "conditionalFormatting", "dataValidations", "hyperlinks", "printOptions", "pageMargins",
  "pageSetup", "headerFooter", "rowBreaks", "colBreaks", "customProperties", "cellWatches",
  "ignoredErrors", "smartTags", "drawing", "legacyDrawing", "legacyDrawingHF", "drawingHF",
  "picture", "oleObjects", "controls", "webPublishItems", "tableParts", "extLst",
]

///|
/// `<autoFilter>` を今のフィルターで書き直す編集を all に入れる。行と列の編集で part_edits が書き直していれば、
/// その文字を元にし、消していれば（行の編集が開いたときの範囲を割った。replay_outside）新しく書く。元の `<filterColumn>` のうち、今の条件と同じものは元の文字のまま写し（属性の hiddenButton なども残す）、
/// 違うものは属性を残して子だけを書き直す。`<sortState>` と `<extLst>` は元のまま残す。フィルターが無くなれば要素を消す。
fn auto_filter_rewrite(
  part : String,
  layout : SheetSource,
  all : Array[TextEdit],
  filter : @core.AutoFilter?,
) -> Unit raise XlsxError {
  let src = layout.src
  let top = layout.top(part)
  let p = layout.prefix
  match top.children.search_by(c => c.name == "autoFilter") {
    Some(i) => {
      let span = top.children[i].span
      let text = take_child_text(src, all, span)
      // 空の文字は part_edits が消した印（take_child_text は消した編集の文字を返す）。元の文字は無いものとして書く
      let orig = if text == "" { None } else { Some(text) }
      let new = match filter {
        None => ""
        Some(af) => auto_filter_text(part, orig, af, p)
      }
      all.push({ start: span.start, end: span.end, text: new, })
    }
    None => {
      guard filter is Some(af) else { return }
      let at = match
        top.children.search_by(c => after_auto_filter.contains(c.name)) {
        Some(k) => top.children[k].span.start
        None =>
          match top.children.last() {
            Some(c) => c.span.end
            None => raise fail(part, "no sheetData")
          }
      }
      all.push({
        start: at,
        end: at,
        text: auto_filter_text(part, None, af, p),
      })
    }
  }
}

///|
/// `<autoFilter>` の文字。orig は元の文字（無ければ新しく書く）。
fn auto_filter_text(
  part : String,
  orig : String?,
  af : @core.AutoFilter,
  p : String,
) -> String raise XlsxError {
  let e = match orig {
    Some(text) => element_of(part, text)
    None => element_of(part, "<\{p}autoFilter ref=\"\{af.range.to_a1()}\"/>")
  }
  set_attr(part, e, "ref", af.range.to_a1())
  let olds : Map[Int32, @xml.Element] = Map([])
  let rest : Array[@xml.Node] = []
  for node in e.children {
    match node {
      Element(fc) if local_name(fc.name) == "filterColumn" =>
        match attr_int(part, fc, "colId") {
          Some(id) => olds[id] = fc
          None => raise fail(part, "filterColumn without colId")
        }
      // 列の間の空白は捨てる（並べ直すので）
      Text(_) => ()
      n => rest.push(n)
    }
  }
  let nodes : Array[@xml.Node] = []
  for c in af.columns {
    let fc = match olds.get(c.col) {
      Some(old) if filter_criterion(old) == c.criterion => old
      Some(old) => {
        let fc = element_of(part, old.to_string())
        fc.children.clear()
        fc.children.append(criterion_nodes(part, c.criterion, p))
        fc
      }
      None =>
        element_of(
          part,
          "<\{p}filterColumn colId=\"\{c.col}\">\{criterion_text(part, c.criterion, p)}</\{p}filterColumn>",
        )
    }
    nodes.push(@xml.Node::element(fc))
  }
  nodes.append(rest)
  e.children.clear()
  e.children.append(nodes)
  e.to_string()
}

///|
/// 条件を書いた子のノード。Kept は複数の子と空白を持ちうるので、包んで読んでから取り出す。
fn criterion_nodes(
  part : String,
  c : @core.FilterCriterion,
  p : String,
) -> Array[@xml.Node] raise XlsxError {
  element_of(part, "<w>\{criterion_text(part, c, p)}</w>").children
}
