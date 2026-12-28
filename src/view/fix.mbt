///|
/// xcel fix の直し 1 つ。サーバー（POST /api/fix）が、値は set と同じ plan_write で、書式は format と同じ with_checked で、
/// 幅と高さは after を書く（before は返事で戻すため）。
#derive(Eq, Debug)
pub(all) enum FixEdit {
  /// セル 1 つの書式の差分。border は辺ごとの替え方（罫線を変えなければ None）
  Format(
    sheet~ : String,
    at~ : @core.CellRef,
    patch~ : @core.FormatPatch,
    border~ : @core.BorderPatch?,
  )
  /// セル 1 つの値。write.expect に直す前の中身を入れ、間に書き換わったセルは plan_write が書かない
  Value(sheet~ : String, write~ : CellWrite)
  /// 列の幅（文字の幅）。before は直す前の幅（None は既定）
  ColWidth(sheet~ : String, col~ : Int32, before~ : Double?, after~ : Double)
  /// 行の高さを中身に合わせる。after は同じ直しの幅と折り返しを当てた後の中身の高さ（None は既定の高さ）
  FitRowHeight(
    sheet~ : String,
    row~ : Int32,
    before~ : @core.RowHeight?,
    after~ : @core.RowHeight?,
  )
}

///|
/// 直しのシートと、指す所。
pub fn FixEdit::target(self : FixEdit) -> (String, FixAt) {
  match self {
    Format(sheet~, at~, ..) => (sheet, Cell(at))
    Value(sheet~, write~) => (sheet, Cell(write.at))
    ColWidth(sheet~, col~, ..) => (sheet, Col(col))
    FitRowHeight(sheet~, row~, ..) => (sheet, Row(row))
  }
}

///|
/// 直せなかったセル。why は理由の種類。`complex-format` は桁区切りを足す形式を組み直せない（通貨、文字、節の分かれた形式、
/// 0 で桁を埋める形式、指数で見せている General）、`unreadable-format` は小数点の前に 0 を足す所の無い形式。
#derive(Eq, Debug)
pub(all) struct FixSkip {
  rule : CheckRule
  sheet : String
  at : @core.CellRef
  why : String
}

///|
/// fix_edits の結果。edits は直しの並び（シートの順、番地の順、規則の順）。どの直しも 1 つのセルに 1 つで、同じセルに
/// 重なる規則は 1 つの直しにまとめる（rules はそのセルを当てた規則）。
#derive(Eq, Debug)
pub(all) struct FixPlan {
  edits : Array[(Array[CheckRule], FixEdit)]
  skipped : Array[FixSkip]
}

///|
/// 名指した規則 rules で当たるセルを直す並び。check が当てるセルと同じ集まり（samples でなく全部）を直す。
/// sheet を省けば全部のシート。range は sheet と一緒のときだけ受け、その中のセルだけを直す。
/// limits は段 C の規則の閾値（column-too-wide の幅の上限）。
/// Err は、直せない規則（登録の fix が Proposes か Cannot）を名指した、規則が空、シートが無い、range だけで sheet が無い。
pub fn fix_edits(
  book : @core.Workbook,
  rules : Array[CheckRule],
  sheet? : String,
  range? : @core.Range,
  limits~ : LayoutLimits = LayoutLimits::default(),
  hyperlinks~ : (String) -> Array[(@core.Range, String)],
) -> Result[FixPlan, String] {
  if fix_request_error(rules, sheet, range) is Some(m) {
    return Err(m)
  }
  let sheets = match sheet {
    Some(n) =>
      match book.sheet(n) {
        Some(s) => [s]
        None => return Err("シートが無い: \{n}")
      }
    None => book.sheets()
  }
  let edits = []
  let skipped = []
  for s in sheets {
    sheet_fixes(
      book,
      s,
      rules,
      range,
      limits,
      hyperlinks(s.name()),
      edits,
      skipped,
    )
  }
  Ok({ edits, skipped, })
}

///|
/// 直す要求の、ブックを見ずに分かる誤り（規則が空、直せない規則、sheet の無い range）。fix_edits と parse_fix_body が使う。
fn fix_request_error(
  rules : Array[CheckRule],
  sheet : String?,
  range : @core.Range?,
) -> String? {
  if rules.is_empty() {
    return Some("rules（--rule）に直す規則の名前を並べる")
  }
  for r in rules {
    if r.spec().fix is (Proposes | Cannot) {
      return Some(
        "\{r.spec().name} は直し方が 1 つに決まらないので fix で直さない",
      )
    }
  }
  if range is Some(_) && sheet is None {
    return Some("range（--range）は sheet（--sheet）と一緒に書く")
  }
  None
}

///|
/// 1 つのセルに集めた直し。
priv struct Pending {
  rules : Array[CheckRule]
  /// 値の直しの、直す前の文字と直した後の文字（number-as-text と padding-spaces が同じセルなら 1 つにまとめる）
  mut text : (String, String)?
  mut patch : @core.FormatPatch
  mut border : @core.BorderPatch?
}

///|
/// unstyled-link の直しが当てる文字の色。Excel の既定のハイパーリンクの色（#0563C1）。
let link_font_color : UInt32 = 0xFF0563C1

///|
fn sheet_fixes(
  book : @core.Workbook,
  sheet : @core.Sheet,
  rules : Array[CheckRule],
  range : @core.Range?,
  limits : LayoutLimits,
  hyperlinks : Array[(@core.Range, String)],
  edits : Array[(Array[CheckRule], FixEdit)],
  skipped : Array[FixSkip],
) -> Unit {
  let name = sheet.name()
  let inside = (at : @core.CellRef) => {
    match range {
      Some(r) => r.contains(at)
      None => true
    }
  }
  let cells : Map[@core.CellRef, Pending] = Map([])
  let at_cell = (at : @core.CellRef, rule : CheckRule) => {
    let p = match cells.get(at) {
      Some(p) => p
      None => {
        let p : Pending = {
          rules: [],
          text: None,
          patch: @core.FormatPatch::none(),
          border: None,
        }
        cells[at] = p
        p
      }
    }
    if !p.rules.contains(rule) {
      p.rules.push(rule)
    }
    p
  }
  let skip = (rule : CheckRule, at : @core.CellRef, why : String) => {
    skipped.push({ rule, sheet: name, at, why, })
  }
  let text_of = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some({ value: Text(t), .. }) => t
      _ => ""
    }
  }
  let (numbers, padded) = text_cells(book, sheet)
  if rules.contains(NumberAsText) {
    for at in numbers.filter(inside) {
      let t = text_of(at)
      at_cell(at, NumberAsText).text = Some((t, trim_spaces(t)))
    }
  }
  if rules.contains(PaddingSpaces) {
    for at in padded.filter(inside) {
      let t = text_of(at)
      let p = at_cell(at, PaddingSpaces)
      if p.text is None {
        p.text = Some((t, trim_spaces(t)))
      }
    }
  }
  let code_of = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) =>
        book.styles.num_fmt_code(look_of(book.styles, c.style).num_fmt_id)
      None => None
    }
  }
  if rules.contains(LeadingDecimalPoint) {
    for at in leading_decimal_cells(book, sheet).filter(inside) {
      match code_of(at).bind(lead_zero) {
        Some(code) => {
          let p = at_cell(at, LeadingDecimalPoint)
          p.patch = { ..p.patch, num_fmt: Some(Code(code)), }
        }
        None => skip(LeadingDecimalPoint, at, "unreadable-format")
      }
    }
  }
  if rules.contains(MissingThousandsSeparator) {
    for at in missing_separator_cells(book, sheet).filter(inside) {
      let shown = match cell_view(book, sheet, at) {
        Some(v) => v.text
        None => ""
      }
      match code_of(at).bind(c => grouped(c, shown)) {
        Some(code) => {
          let p = at_cell(at, MissingThousandsSeparator)
          p.patch = { ..p.patch, num_fmt: Some(Code(code)), }
        }
        None => skip(MissingThousandsSeparator, at, "complex-format")
      }
    }
  }
  if rules.contains(ItalicOrUnderline) {
    for at in italic_cells(book, sheet).filter(inside) {
      let p = at_cell(at, ItalicOrUnderline)
      p.patch = { ..p.patch, italic: Some(false), }
    }
  }
  if rules.contains(UnstyledLink) {
    let plain = book.styles.fonts.get(0).unwrap_or(@core.Font::default()).color
    for at in unstyled_link_cells(book, sheet, hyperlinks).filter(inside) {
      let p = at_cell(at, UnstyledLink)
      let color = match sheet.get(at) {
        Some(c) => look_of(book.styles, c.style).font.color
        None => None
      }
      // 書き手が色を選んでいなければ（自動か、ブックの既定のフォントの色）、Excel の既定のハイパーリンクの色にする。
      // 選んだ色は、リンクの色と見分けられないので変えず、下線だけを付ける
      let chosen = !(color is (None | Some(Auto))) && color != plain
      p.patch = {
        ..p.patch,
        underline: Some(true),
        font_color: if chosen {
          p.patch.font_color
        } else {
          Some(SetColor(Rgb(link_font_color)))
        },
      }
    }
  }
  if rules.contains(NumberInTextColumn) {
    let converted = rules.contains(NumberAsText)
    for at in number_in_text_cells(book, sheet, converted~).filter(inside) {
      let p = at_cell(at, NumberInTextColumn)
      p.patch = { ..p.patch, horizontal: Some(@core.HAlign::Left), }
    }
  }
  if rules.contains(HeavyBorders) {
    let hits = border_hits(book, sheet)
    let border_at = (at : @core.CellRef) => {
      match sheet.get(at) {
        Some(c) => look_of(book.styles, c.style).border
        None => @core.Border::none()
      }
    }
    let thin = (s : @core.BorderSide?) => {
      match s {
        Some(side) if heavy(side.style) =>
          Some(@core.SidePatch::Draw({ ..side, style: Thin, }))
        _ => None
      }
    }
    for at in hits.heavy.filter(inside) {
      let b = border_at(at)
      at_cell(at, HeavyBorders).border = Some({
        left: thin(b.left),
        right: thin(b.right),
        top: thin(b.top),
        bottom: thin(b.bottom),
      })
    }
    // 格子は縦の線を消し、横の線だけの表にする。境の線は隣のセルの向かいの辺に書かれていることもある（border_hits も
    // そう数える）ので、左右の隣のセルの向かいの辺も消す（値の無いセル、表の外のセルも）
    // FIXME: 格子の直し方（縦の線を消すか、内側の線を全部消すか）は pomesaka の答え待ちで、縦の線を消す案で仮に置いた
    let grid = @hashset.HashSet::from_array(hits.grid)
    let erase = (at : @core.CellRef, left : Bool) => {
      let b = border_at(at)
      guard (if left { b.left } else { b.right }) is Some(_) ||
        grid.contains(at) else {
        return
      }
      let p = at_cell(at, HeavyBorders)
      let base = p.border.unwrap_or({
        left: None,
        right: None,
        top: None,
        bottom: None,
      })
      p.border = Some(
        if left {
          { ..base, left: Some(Erase), }
        } else {
          { ..base, right: Some(Erase), }
        },
      )
    }
    for at in hits.grid.filter(inside) {
      erase(at, true)
      erase(at, false)
      if at.col > 0 {
        erase({ ..at, col: at.col - 1, }, false)
      }
      if at.col + 1 < @core.MAX_COLS {
        erase({ ..at, col: at.col + 1, }, true)
      }
    }
  }
  if rules.contains(DoubledBottomBorder) {
    for d in doubled_bottom_cells(book, sheet) {
      guard inside(d.at) else { continue }
      let p = at_cell(d.at, DoubledBottomBorder)
      let base = p.border.unwrap_or({
        left: None,
        right: None,
        top: None,
        bottom: None,
      })
      p.border = Some({
        ..base,
        bottom: Some(
          match d.inner {
            Some(side) => @core.SidePatch::Draw(side)
            None => Erase
          },
        ),
      })
    }
  }
  let layout = layout_fixes(book, sheet, rules, range, limits, estimate_px)
  for c in layout.cells {
    let (at, rule, patch) = c
    let p = at_cell(at, rule)
    p.patch = {
      ..p.patch,
      wrap: if patch.wrap is Some(_) {
        patch.wrap
      } else {
        p.patch.wrap
      },
      vertical: if patch.vertical is Some(_) {
        patch.vertical
      } else {
        p.patch.vertical
      },
    }
  }
  let ats : Array[@core.CellRef] = cells.keys().collect()
  ats.sort()
  for at in ats {
    let p = cells[at]
    p.rules.sort_by_key(CheckRule::rank)
    match p.text {
      Some((before, after)) => {
        // 数に読める文字は、打ち直したのと同じに読む（`30%` は 0.3 と百分率の形式）
        let input = parse_input(after)
        let input = if p.rules.contains(NumberAsText) {
          input
        } else {
          { entry: Value(Text(after)), num_fmt: None, }
        }
        edits.push(
          (
            p.rules.filter(r => r.spec().fix is FixesValues),
            Value(sheet=name, write={
              at,
              entry: input.entry,
              expect: Some(Value(Text(before))),
              style: input.num_fmt.map(f => StyleWrite::Typed(f)),
              kind: None,
            }),
          ),
        )
      }
      None => ()
    }
    if p.patch != @core.FormatPatch::none() || p.border is Some(_) {
      edits.push(
        (
          p.rules.filter(r => r.spec().fix is Fixes),
          Format(sheet=name, at~, patch=p.patch, border=p.border),
        ),
      )
    }
  }
  // 幅と高さはセルの後。サーバーは書式、幅、高さ、値の順に当てる
  for w in layout.widths {
    edits.push(([w.0], ColWidth(sheet=name, col=w.1, before=w.2, after=w.3)))
  }
  for h in layout.heights {
    edits.push((h.0, FitRowHeight(sheet=name, row=h.1, before=h.2, after=h.3)))
  }
}

///|
/// 表示の形式の、小数点の前に 0 の無い節を、0 から書く形にする（`#.00` → `0.00`、`.00` → `0.00`、`#,###.##` → `#,##0.##`）。
/// 引用符の中、`\` の次、角括弧の中は変えない。変わらなければ None。
fn lead_zero(code : String) -> String? {
  let cs = code.to_array()
  let out = StringBuilder()
  let mut quoted = false
  let mut bracket = false
  let mut changed = false
  let mut i = 0
  while i < cs.length() {
    let c = cs[i]
    if quoted {
      quoted = c != '"'
    } else if bracket {
      bracket = c != ']'
    } else if c == '"' {
      quoted = true
    } else if c == '[' {
      bracket = true
    } else if c == '\\' && i + 1 < cs.length() {
      out.write_char(c)
      out.write_char(cs[i + 1])
      i = i + 2
      continue
    } else if c == '.' {
      // 直前に書いた字句が # か ? なら 0 に替え、桁の字句が無ければ 0 を足す
      let s = out.to_string()
      let last = s.to_array().last()
      match last {
        Some('#' | '?') => {
          out.reset()
          out.write_string(s.clamped_view(end=s.length() - 1).to_owned())
          out.write_char('0')
          changed = true
        }
        Some('0') => ()
        _ => {
          out.write_char('0')
          changed = true
        }
      }
    }
    out.write_char(c)
    i = i + 1
  }
  if changed {
    Some(out.to_string())
  } else {
    None
  }
}

///|
/// 桁区切りを付けた表示の形式。小数は、General なら見えている文字（shown）の桁の `0`、`0`、`#`、`.` だけの形式なら今の小数の部分。
/// 通貨、文字、節の分かれた形式（`;`）、0 で桁を埋める形式は組み直さず None。
fn grouped(code : String, shown : String) -> String? {
  let decimals = if code == "General" {
    // 指数で見せている数は、桁を決められない
    guard !shown.contains("E") else { return None }
    match shown.find(".") {
      Some(k) => shown.length() - k - 1
      None => 0
    }
  } else {
    guard code.iter().all(c => c is ('0' | '#' | '.')) else { return None }
    // 整数の部分が 1 字の形式だけ（`0`、`#`、`0.00`）。`000000` のように 0 で桁を埋める形式は、桁区切りにすると埋めた 0 が消える
    let int_part = match code.find(".") {
      Some(k) => code.clamped_view(end=k)
      None => code[:]
    }
    guard int_part.length() == 1 else { return None }
    // 小数の部分（`.00`、`.##`）は今の形式のまま残す
    return Some(
      match code.find(".") {
        Some(k) => "#,##0" + code.clamped_view(start=k).to_owned()
        None => "#,##0"
      },
    )
  }
  let zeros = String::make(decimals, '0')
  Some(if decimals > 0 { "#,##0.\{zeros}" } else { "#,##0" })
}

///|
/// POST /api/fix の本文。`{"sheet"?, "rules": [名前], "range"?, "dry_run"?, "base"?, "max_col_chars"?, "max_lines"?, "height_slack"?}`。
#derive(Eq, Debug)
pub(all) struct FixBody {
  sheet : String?
  rules : Array[CheckRule]
  range : @core.Range?
  dry_run : Bool
  base : Int32?
  /// 段 C の規則の閾値
  limits : LayoutLimits
}

///|
/// 本文を読む。規則の名前は登録にあるものだけで、直せない規則（Proposes）も断る（fix_edits と同じ文）。
pub fn parse_fix_body(j : Json) -> Result[FixBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  let sheet = match o.get("sheet") {
    None | Some(Null) => None
    Some(String(s)) => Some(s)
    Some(_) => return Err("sheet はシートの名前の文字")
  }
  guard o.get("rules") is Some(Array(names)) else {
    return Err("rules に直す規則の名前を並べる")
  }
  let rules = []
  for n in names {
    guard n is String(name) && CheckRule::parse(name) is Some(r) else {
      return Err("知らない規則: \{n.stringify()}")
    }
    if !rules.contains(r) {
      rules.push(r)
    }
  }
  let range = match o.get("range") {
    None | Some(Null) => None
    Some(String(a1)) =>
      match @core.Range::parse(a1) {
        Some(r) => Some(r)
        None => return Err("range が読めない: \{a1}")
      }
    Some(_) => return Err("range は A1:H20 の形の文字")
  }
  if fix_request_error(rules, sheet, range) is Some(m) {
    return Err(m)
  }
  let dry_run = match o.get("dry_run") {
    None | Some(Null) | Some(False) => false
    Some(True) => true
    Some(_) => return Err("dry_run は真偽")
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  // too-many-lines は直さないので、max_lines は直しに効かない。効くと思って渡した値を黙って捨てない
  if o.get("max_lines") is Some(_) {
    return Err("max_lines は check の閾値で、fix では使わない")
  }
  let limits = match parse_layout_limits(o) {
    Ok(l) => l
    Err(e) => return Err(e)
  }
  Ok({ sheet, rules, range, dry_run, base, limits, })
}

///|
/// 直せなかったセルの JSON。`{"rule", "sheet", "at", "why"}`。
pub fn FixSkip::to_json(self : FixSkip) -> Json {
  {
    "rule": Json::string(self.rule.spec().name),
    "sheet": Json::string(self.sheet),
    "at": Json::string(self.at.to_a1()),
    "why": Json::string(self.why),
  }
}

///|
/// parse_fix_body の逆。CLI が本文を組むのに使う。
pub fn FixBody::to_json(self : FixBody) -> Json {
  let o : Map[String, Json] = {
    "rules": Json::array(self.rules.map(r => Json::string(r.spec().name))),
    "dry_run": Json::boolean(self.dry_run),
  }
  if self.sheet is Some(s) {
    o["sheet"] = Json::string(s)
  }
  if self.range is Some(r) {
    o["range"] = Json::string(r.to_a1())
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  o["max_col_chars"] = Json::number(self.limits.max_col_chars.to_double())
  o["height_slack"] = Json::number(self.limits.height_slack_lines.to_double())
  Json::object(o)
}
