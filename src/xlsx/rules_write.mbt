///|
/// 条件付き書式（`<conditionalFormatting>`）と入力規則（`<dataValidations>`）の書き直し。
/// モデルの規則が元（行の編集を当て直した後）と違うシートだけで呼ぶ。変わっていない組と規則は元の文字を写し
/// （Excel が書く xr:uid や colorScale の子を落とさない）、priority だけが変わった規則は元の文字の priority だけを替える。
/// 元の文字は、行と列の編集で part_edits が書き直していればその文字を使う（all のその編集を置き換える）。

///|
/// `<dataValidations>` より後ろに来る子（CT_Worksheet の順）。`<conditionalFormatting>` の後ろはこれに dataValidations を足す。
let after_data_validations : Array[String] = [
  "hyperlinks", "printOptions", "pageMargins", "pageSetup", "headerFooter", "rowBreaks",
  "colBreaks", "customProperties", "cellWatches", "ignoredErrors", "smartTags", "drawing",
  "legacyDrawing", "legacyDrawingHF", "drawingHF", "picture", "oleObjects", "controls",
  "webPublishItems", "tableParts", "extLst",
]

///|
/// 根の直下の子 c の今の文字。part_edits が書き直していれば、その文字を all から抜いて返す。
fn take_child_text(
  src : String,
  all : Array[(Int32, Int32, String)],
  span : Span,
) -> String {
  match all.search_by(e => e.0 == span.start && e.1 == span.end) {
    Some(j) => all.remove(j).2
    None => src.unsafe_substring(start=span.start, end=span.end)
  }
}

///|
/// 子の要素 name の文字を順に。
fn element_children(
  part : String,
  text : String,
  name : String,
) -> Array[String] raise XlsxError {
  let top = top_level(part, text)
  top.children
  .filter(c => c.name == name)
  .map(c => text.unsafe_substring(start=c.span.start, end=c.span.end))
}

///|
/// 開始タグの文字（`<x a="1">` か `<x a="1"/>`）。
fn start_tag_text(part : String, text : String) -> String raise XlsxError {
  let top = top_level(part, text)
  text.unsafe_substring(start=top.root.start, end=top.root.tag_end)
}

///|
/// 元の要素を消し、first の位置に text を置く編集を all に入れる。元が無ければ、after の子の前（無ければ最後の子の後）に足す。
fn replace_elements(
  part : String,
  src : String,
  all : Array[(Int32, Int32, String)],
  spans : Array[Span],
  after : Array[String],
  text : String,
) -> Unit raise XlsxError {
  match spans {
    [first, .. rest] => {
      all.push((first.start, first.end, text))
      for s in rest {
        all.push((s.start, s.end, ""))
      }
    }
    [] => {
      if text == "" {
        return
      }
      let top = top_level(part, src)
      let at = match top.children.search_by(c => after.contains(c.name)) {
        Some(k) => top.children[k].span.start
        None =>
          match top.children.last() {
            Some(c) => c.span.end
            None => raise fail(part, "no sheetData")
          }
      }
      all.push((at, at, text))
    }
  }
}

///|
fn attr_text(part : String, s : String) -> String raise XlsxError {
  @xml.escape_attr(s, Double) catch {
    e => raise fail(part, "cannot write an attribute: \{e}")
  }
}

///|
/// 新しく書く `<cfRule>`。
fn cf_rule_xml(
  part : String,
  p : String,
  r : @core.CfRule,
) -> String raise XlsxError {
  let (kind, op, fs) = match r.kind {
    Expression(f) => ("expression", None, [f])
    CellIs(c) => {
      let (op, fs) = (c.operator(), c.formulas())
      ("cellIs", Some(op), fs)
    }
    DuplicateValues => ("duplicateValues", None, [])
    UniqueValues => ("uniqueValues", None, [])
    Unsupported(t) =>
      raise fail(part, "a \{t} conditional format rule cannot be written")
  }
  let out = StringBuilder()
  out.write_string("<\{p}cfRule type=\"\{kind}\"")
  if r.dxf is Some(d) {
    out.write_string(" dxfId=\"\{d}\"")
  }
  out.write_string(" priority=\"\{r.priority}\"")
  if r.stop_if_true {
    out.write_string(" stopIfTrue=\"1\"")
  }
  if op is Some(o) {
    out.write_string(" operator=\"\{o}\"")
  }
  if fs.is_empty() {
    out.write_string("/>")
  } else {
    out.write_string(">")
    for f in fs {
      out.write_string("<\{p}formula>\{xml_text(part, f)}</\{p}formula>")
    }
    out.write_string("</\{p}cfRule>")
  }
  out.to_string()
}

///|
/// 元の規則の文字の priority を替える。
fn with_priority(
  part : String,
  text : String,
  priority : Int32,
) -> String raise XlsxError {
  let tag = start_tag_text(part, text)
  start_tag(part, tag, [("priority", Some(priority.to_string()))]) +
  text.unsafe_substring(start=tag.length(), end=text.length())
}

///|
/// `<conditionalFormatting>` を今の規則 cur で書き直す編集を all に入れる。orig は行の編集を当て直した元のシート。
fn cf_rewrite(
  part : String,
  layout : SheetLayout,
  all : Array[(Int32, Int32, String)],
  orig : Array[@core.ConditionalFormat],
  cur : Array[@core.ConditionalFormat],
) -> Unit raise XlsxError {
  let src = layout.src
  let p = layout.prefix
  let top = top_level(part, src)
  let spans = top.children
    .filter(c => c.name == "conditionalFormatting")
    .map(c => c.span)
  // 行と列の編集が消した組（part_edits が空の文字に書き直したもの）は、当て直した元（orig）に無い
  let texts = []
  for s in spans {
    let text = take_child_text(src, all, s)
    if text != "" {
      texts.push(text)
    }
  }
  guard texts.length() == orig.length() else {
    raise fail(
      part, "the conditional formats in the part do not match the model",
    )
  }
  // 元の規則の（組の番号, 規則, 文字）。使ったものは印を付けて、同じ文字を 2 度写さない
  let rules : Array[(Int32, @core.CfRule, String)] = []
  for k, cf in orig {
    let rule_texts = element_children(part, texts[k], "cfRule")
    guard rule_texts.length() == cf.rules.length() else {
      raise fail(part, "the cfRule elements do not match the model")
    }
    for j, r in cf.rules {
      rules.push((k, r, rule_texts[j]))
    }
  }
  let used_rule = Array::make(rules.length(), false)
  let used_block = Array::make(orig.length(), false)
  let out = StringBuilder()
  for cf in cur {
    // 組がそのまま元と同じなら、組の文字を写す
    match orig.search_by(o => o == cf) {
      Some(k) if !used_block[k] => {
        used_block[k] = true
        for i, r in rules {
          if r.0 == k {
            used_rule[i] = true
          }
        }
        out.write_string(texts[k])
        continue
      }
      _ => ()
    }
    // 範囲が同じ元の組があれば、その開始タグ（sqref のほかの属性）を使う
    let tag = match orig.search_by(o => o.ranges == cf.ranges) {
      Some(k) => start_tag_text(part, texts[k])
      None => "<\{p}conditionalFormatting>"
    }
    let tag = start_tag(part, tag, [("sqref", Some(sqref_text(cf.ranges)))])
    let (open, close) = open_close(tag)
    out.write_string(open)
    for r in cf.rules {
      let same = (o : @core.CfRule) => {
        { ..o, priority: 0, } == { ..r, priority: 0, }
      }
      let mut found = None
      for i, x in rules {
        if !used_rule[i] && same(x.1) {
          found = Some(i)
          break
        }
      }
      match found {
        Some(i) => {
          used_rule[i] = true
          let (_, o, text) = rules[i]
          out.write_string(
            if o.priority == r.priority {
              text
            } else {
              with_priority(part, text, r.priority)
            },
          )
        }
        None => out.write_string(cf_rule_xml(part, p, r))
      }
    }
    out.write_string(close)
  }
  replace_elements(
    part,
    src,
    all,
    spans,
    ["dataValidations", ..after_data_validations],
    out.to_string(),
  )
}

///|
/// 新しく書く `<dataValidation>`。省ける属性（既定と同じ値）は書かない。
fn validation_xml(
  part : String,
  p : String,
  v : @core.DataValidation,
) -> String raise XlsxError {
  let (kind, cmp, fs) = match v.kind {
    AnyValue => ("none", None, [])
    List(f) => ("list", None, [f])
    Custom(f) => ("custom", None, [f])
    Whole(c) => ("whole", Some(c), [])
    Decimal(c) => ("decimal", Some(c), [])
    Date(c) => ("date", Some(c), [])
    Time(c) => ("time", Some(c), [])
    TextLength(c) => ("textLength", Some(c), [])
  }
  let (op, fs) = match cmp {
    Some(c) => {
      let (op, fs) = (c.operator(), c.formulas())
      (if op == "between" { None } else { Some(op) }, fs)
    }
    None => (None, fs)
  }
  let out = StringBuilder()
  out.write_string("<\{p}dataValidation")
  if kind != "none" {
    out.write_string(" type=\"\{kind}\"")
  }
  match v.error_style {
    Stop => ()
    Warning => out.write_string(" errorStyle=\"warning\"")
    Information => out.write_string(" errorStyle=\"information\"")
  }
  if op is Some(o) {
    out.write_string(" operator=\"\{o}\"")
  }
  if v.allow_blank {
    out.write_string(" allowBlank=\"1\"")
  }
  // showDropDown="1" は「ドロップダウンを出さない」の意味
  if !v.show_dropdown {
    out.write_string(" showDropDown=\"1\"")
  }
  if v.show_prompt {
    out.write_string(" showInputMessage=\"1\"")
  }
  if v.show_error {
    out.write_string(" showErrorMessage=\"1\"")
  }
  if v.error is Some(m) {
    out.write_string(" errorTitle=\"\{attr_text(part, m.title)}\"")
    out.write_string(" error=\"\{attr_text(part, m.text)}\"")
  }
  if v.prompt is Some(m) {
    out.write_string(" promptTitle=\"\{attr_text(part, m.title)}\"")
    out.write_string(" prompt=\"\{attr_text(part, m.text)}\"")
  }
  out.write_string(" sqref=\"\{sqref_text(v.ranges)}\"")
  if fs.is_empty() {
    out.write_string("/>")
  } else {
    out.write_string(">")
    for i, f in fs {
      let n = i + 1
      out.write_string(
        "<\{p}formula\{n}>\{xml_text(part, f)}</\{p}formula\{n}>",
      )
    }
    out.write_string("</\{p}dataValidation>")
  }
  out.to_string()
}

///|
/// `<dataValidations>` を今の入力規則 cur で書き直す編集を all に入れる。orig は行の編集を当て直した元のシート。
/// 規則が無くなれば要素を消す。元の開始タグの属性は残し、count だけを直す。
fn validations_rewrite(
  part : String,
  layout : SheetLayout,
  all : Array[(Int32, Int32, String)],
  orig : Array[@core.DataValidation],
  cur : Array[@core.DataValidation],
) -> Unit raise XlsxError {
  let src = layout.src
  let p = layout.prefix
  let top = top_level(part, src)
  let spans = top.children
    .filter(c => c.name == "dataValidations")
    .map(c => c.span)
  let text = match spans {
    [s, ..] => take_child_text(src, all, s)
    [] => ""
  }
  // 行と列の編集が要素を消したら（part_edits が空の文字に書き直したら）、元に無いものとして書く
  let (tag, old) = if text == "" {
    ("<\{p}dataValidations>", [])
  } else {
    (start_tag_text(part, text), element_children(part, text, "dataValidation"))
  }
  guard old.length() == orig.length() else {
    raise fail(part, "the dataValidation elements do not match the model")
  }
  let used = Array::make(orig.length(), false)
  let text = if cur.is_empty() {
    ""
  } else {
    let tag = start_tag(part, tag, [("count", Some(cur.length().to_string()))])
    let (open, close) = open_close(tag)
    let out = StringBuilder()
    out.write_string(open)
    for v in cur {
      let mut found = None
      for i, o in orig {
        if !used[i] && o == v {
          found = Some(i)
          break
        }
      }
      match found {
        Some(i) => {
          used[i] = true
          out.write_string(old[i])
        }
        None => out.write_string(validation_xml(part, p, v))
      }
    }
    out.write_string(close)
    out.to_string()
  }
  replace_elements(part, src, all, spans, after_data_validations, text)
}
