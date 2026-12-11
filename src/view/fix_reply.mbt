///|
/// 当てた直しの罫線の 1 辺の替え方（返事の border の 1 辺）。返事は線の形だけを書くので、FixEdit の SidePatch から線の色を
/// 落としたもの。JSON は線の形の名前（`"thin"` など）か `"erase"`。
#derive(Eq, Debug)
pub(all) enum SideFix {
  Line(@core.LineStyle)
  Erase
}

///|
/// 当てた直しの罫線の替え方。None の辺は変えない。
#derive(Eq, Debug)
pub(all) struct BorderFix {
  left : SideFix?
  right : SideFix?
  top : SideFix?
  bottom : SideFix?
}

///|
/// 直し 1 件で変えたもの。
#derive(Eq, Debug)
pub(all) enum FixedChange {
  /// 値の直し。before は直す前の中身（plan_write に渡した expect。無ければ None）
  Value(before~ : Entry?, after~ : Entry)
  /// 書式の直し。替える所だけを持つ。styles は当てる前と後の書式の番号で、当てた直しだけが持つ（dry_run では None）。
  /// 戻すときは、当てる前の番号を POST /api/format の restore で当てる
  Format(
    num_fmt~ : @core.NumFmtSpec?,
    italic~ : Bool?,
    border~ : BorderFix?,
    styles~ : (Int32, Int32)?,
  )
}

///|
/// POST /api/fix の返事の fixed の 1 件。rules はそのセルを当てた規則。
#derive(Eq, Debug)
pub(all) struct Fixed {
  rules : Array[CheckRule]
  sheet : String
  at : @core.CellRef
  change : FixedChange
}

///|
/// 直しの並びの 1 件（fix_edits の結果）から。styles は当てた書式の直しの、当てる前と後の書式の番号（値の直しでは使わない）。
pub fn Fixed::of_edit(
  rules : Array[CheckRule],
  edit : FixEdit,
  styles? : (Int32, Int32),
) -> Fixed {
  match edit {
    Value(sheet~, write~) =>
      {
        rules,
        sheet,
        at: write.at,
        change: Value(before=write.expect, after=write.entry),
      }
    Format(sheet~, at~, patch~, border~) => {
      let side = (p : @core.SidePatch?) => {
        match p {
          Some(Draw(s)) => Some(SideFix::Line(s.style))
          Some(Erase) => Some(SideFix::Erase)
          None => None
        }
      }
      {
        rules,
        sheet,
        at,
        change: Format(
          num_fmt=patch.num_fmt,
          italic=patch.italic,
          border=border.map(b => {
            left: side(b.left),
            right: side(b.right),
            top: side(b.top),
            bottom: side(b.bottom),
          }),
          styles~,
        ),
      }
    }
  }
}

///|
/// `{"rules", "sheet", "at", …}`。値は `before`（無ければ null）と `after`（set の written と同じ Entry::to_json の形）、
/// 書式は替える所だけ（`num_fmt`、`italic`、`border`: 辺ごとに `"thin"` などの線か `"erase"`）と、当てたら `style_before` と `style_after`。
pub fn Fixed::to_json(self : Fixed) -> Json {
  let o : Map[String, Json] = {
    "rules": Json::array(self.rules.map(r => Json::string(r.spec().name))),
    "sheet": Json::string(self.sheet),
    "at": Json::string(self.at.to_a1()),
  }
  match self.change {
    Value(before~, after~) => {
      o["before"] = match before {
        Some(e) => e.to_json()
        None => Json::null()
      }
      o["after"] = after.to_json()
    }
    Format(num_fmt~, italic~, border~, styles~) => {
      match num_fmt {
        Some(Code(c)) => o["num_fmt"] = Json::string(c)
        Some(Builtin(n)) => o["num_fmt"] = Json::number(n.to_double())
        None => ()
      }
      if italic is Some(i) {
        o["italic"] = Json::boolean(i)
      }
      if border is Some(b) {
        let sides : Map[String, Json] = Map([])
        let put = (name : String, p : SideFix?) => {
          match p {
            Some(Line(style)) => sides[name] = Json::string(style.to_attr())
            Some(Erase) => sides[name] = Json::string("erase")
            None => ()
          }
        }
        put("left", b.left)
        put("right", b.right)
        put("top", b.top)
        put("bottom", b.bottom)
        o["border"] = Json::object(sides)
      }
      if styles is Some((before, after)) {
        o["style_before"] = Json::number(before.to_double())
        o["style_after"] = Json::number(after.to_double())
      }
    }
  }
  Json::object(o)
}

///|
/// Fixed::to_json の形から。after があれば値の直し、無ければ書式の直し。
pub fn Fixed::of_json(j : Json) -> Result[Fixed, String] {
  guard j is Object(o) else {
    return Err("fixed の項目がオブジェクトでない")
  }
  let rules = match
    list_of(o, "rules", r => {
      match r {
        String(name) if CheckRule::parse(name) is Some(rule) => Ok(rule)
        _ => Err("fixed の rules に知らない規則がある")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("fixed に sheet が無い")
  }
  guard o.get("at") is Some(String(a)) && @core.CellRef::parse(a) is Some(at) else {
    return Err("fixed の at が番地でない")
  }
  let change = match o.get("after") {
    Some(a) => {
      let after = match entry_of_json(a) {
        Ok(e) => e
        Err(m) => return Err("fixed の after: " + m)
      }
      let before = match o.get("before") {
        Some(Null) => None
        Some(b) =>
          match entry_of_json(b) {
            Ok(e) => Some(e)
            Err(m) => return Err("fixed の before: " + m)
          }
        None => return Err("fixed に before が無い")
      }
      FixedChange::Value(before~, after~)
    }
    None => {
      let num_fmt = match o.get("num_fmt") {
        None => None
        Some(String(c)) => Some(@core.NumFmtSpec::Code(c))
        Some(Number(n, ..)) => Some(@core.NumFmtSpec::Builtin(n.to_int()))
        Some(_) => return Err("fixed の num_fmt を読めない")
      }
      let italic = match o.get("italic") {
        None => None
        Some(True) => Some(true)
        Some(False) => Some(false)
        Some(_) => return Err("fixed の italic が真偽でない")
      }
      let border = match o.get("border") {
        None => None
        Some(Object(b)) => {
          let side = (name : String) => {
            match b.get(name) {
              None => Ok(None)
              Some(String("erase")) => Ok(Some(SideFix::Erase))
              Some(String(s)) if @core.LineStyle::parse(s) is Some(style) =>
                Ok(Some(SideFix::Line(style)))
              Some(_) => Err("fixed の border の \{name} を読めない")
            }
          }
          let left = match side("left") {
            Ok(s) => s
            Err(m) => return Err(m)
          }
          let right = match side("right") {
            Ok(s) => s
            Err(m) => return Err(m)
          }
          let top = match side("top") {
            Ok(s) => s
            Err(m) => return Err(m)
          }
          let bottom = match side("bottom") {
            Ok(s) => s
            Err(m) => return Err(m)
          }
          Some({ left, right, top, bottom, })
        }
        Some(_) => return Err("fixed の border がオブジェクトでない")
      }
      let styles = match (o.get("style_before"), o.get("style_after")) {
        (None, None) => None
        (Some(Number(b, ..)), Some(Number(a, ..))) =>
          Some((b.to_int(), a.to_int()))
        _ =>
          return Err("fixed の style_before と style_after を読めない")
      }
      FixedChange::Format(num_fmt~, italic~, border~, styles~)
    }
  }
  Ok({ rules, sheet, at, change, })
}

///|
/// FixSkip::to_json の形から。
pub fn FixSkip::of_json(j : Json) -> Result[FixSkip, String] {
  guard j is Object(o) &&
    o.get("rule") is Some(String(name)) &&
    CheckRule::parse(name) is Some(rule) &&
    o.get("sheet") is Some(String(sheet)) &&
    o.get("at") is Some(String(a)) &&
    @core.CellRef::parse(a) is Some(at) &&
    o.get("why") is Some(String(why)) else {
    return Err("skipped の項目を読めない")
  }
  Ok({ rule, sheet, at, why, })
}

///|
/// 当てようとして書けなかったもの（POST /api/fix の返事の failed の 1 件）。
#derive(Eq, Debug)
pub(all) enum FixFailed {
  /// set と同じ道で値を書かなかったセル。`{"sheet", "at", "why": CellSkip の JSON}`
  Cell(sheet~ : String, skip~ : CellSkip)
  /// シートが断った書式の直しか値の直し。`{"sheet", "why": 断りの文}`
  Sheet(sheet~ : String, message~ : String)
}

///|
pub fn FixFailed::to_json(self : FixFailed) -> Json {
  match self {
    Cell(sheet~, skip~) =>
      {
        "sheet": Json::string(sheet),
        "at": Json::string(skip.at.to_a1()),
        "why": skip.to_json(),
      }
    Sheet(sheet~, message~) =>
      { "sheet": Json::string(sheet), "why": Json::string(message) }
  }
}

///|
pub fn FixFailed::of_json(j : Json) -> Result[FixFailed, String] {
  guard j is Object(o) && o.get("sheet") is Some(String(sheet)) else {
    return Err("failed の項目に sheet が無い")
  }
  match o.get("why") {
    Some(String(message)) => Ok(Sheet(sheet~, message~))
    Some(w) =>
      CellSkip::of_json(w)
      .map(skip => FixFailed::Cell(sheet~, skip~))
      .map_err(m => "failed の why: " + m)
    None => Err("failed の項目に why が無い")
  }
}

///|
/// POST /api/fix の返事（event: fix の data も同じ形）。サーバーは to_json で書く。
/// FIXME: 画面（web/flash_ui.mbt）が event: fix の data を of_json で読む
/// `{"version", "sheet"?, "dry_run", "fixed", "skipped", "failed", "renamed"?}`。sheet は直した最初のシート
/// （直すものが無ければ本文の sheet）。skipped は fix_edits が直さないと決めたセル。
#derive(Eq, Debug)
pub(all) struct FixReply {
  version : Int32
  sheet : String?
  dry_run : Bool
  fixed : Array[Fixed]
  skipped : Array[FixSkip]
  failed : Array[FixFailed]
  renamed : Array[TableRename]
}

///|
pub fn FixReply::to_json(self : FixReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "dry_run": Json::boolean(self.dry_run),
    "fixed": Json::array(self.fixed.map(f => f.to_json())),
    "skipped": Json::array(self.skipped.map(k => k.to_json())),
    "failed": Json::array(self.failed.map(f => f.to_json())),
  }
  if self.sheet is Some(s) {
    o["sheet"] = Json::string(s)
  }
  if !self.renamed.is_empty() {
    o["renamed"] = Json::array(self.renamed.map(r => r.to_json()))
  }
  Json::object(o)
}

///|
pub fn FixReply::of_json(j : Json) -> Result[FixReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match o.get("sheet") {
    None => None
    Some(String(s)) => Some(s)
    Some(_) => return Err("sheet が文字でない")
  }
  let dry_run = match o.get("dry_run") {
    Some(True) => true
    Some(False) => false
    _ => return Err("dry_run が真偽でない")
  }
  let fixed = match list_of(o, "fixed", Fixed::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skipped = match list_of(o, "skipped", FixSkip::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let failed = match list_of(o, "failed", FixFailed::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let renamed = match list_of(o, "renamed", TableRename::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ version, sheet, dry_run, fixed, skipped, failed, renamed, })
}
