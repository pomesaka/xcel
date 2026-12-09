///|
/// 削除を元に戻した返事の restored。サーバーの控えで書き戻したコメントと、削除の後にほかで変わったので書き戻さなかったもの。
#derive(Eq, Debug)
pub(all) struct LinesRestored {
  comments : Array[String]
  /// Part と Formula だけが入る
  skipped : Array[RestoreSkip]
}

///|
/// POST /api/rows/*、/api/cols/*（挿入と削除）と /api/cells/* の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "edit": line_edit_json の形, "changed", "comments_removed": [id], "circular",
/// "undo": 逆の口へ送る本文 | null, "same_rows", "undo_blocked"?, "restored"?: {"comments", "skipped"}}`。
/// undo は、挿入なら削除の口、削除なら挿入の口へ送る本文で、戻せない削除なら null（理由は undo_blocked）。
#derive(Eq, Debug)
pub(all) struct LinesReply {
  version : Int32
  sheet : String
  edit : @core.LineEdit
  changed : Int32
  comments_removed : Array[String]
  circular : Json
  undo : RowsBody?
  /// 戻せない削除の理由
  undo_blocked : String?
  /// 削除を元に戻した返事だけが持つ
  restored : LinesRestored?
  layout : RowsLayout
}

///|
pub fn LinesReply::to_json(self : LinesReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "edit": line_edit_json(self.edit),
    "changed": Json::number(self.changed.to_double()),
    "comments_removed": Json::array(
      self.comments_removed.map(id => Json::string(id)),
    ),
    "circular": self.circular,
    "undo": match self.undo {
      Some(u) => u.to_json()
      None => Json::null()
    },
  }
  self.layout.put_same(o)
  if self.undo_blocked is Some(why) {
    o["undo_blocked"] = Json::string(why)
  }
  if self.restored is Some(r) {
    o["restored"] = {
      "comments": Json::array(r.comments.map(id => Json::string(id))),
      "skipped": Json::array(r.skipped.map(k => k.to_json())),
    }
  }
  Json::object(o)
}

///|
/// 編集 edit を元に戻す編集（undo の本文の編集）。挿入は削除に、削除は挿入にする。
pub fn reverse_line_edit(edit : @core.LineEdit) -> @core.LineEdit {
  match edit {
    Insert(axis~, at~, count~, across~) => Delete(axis~, at~, count~, across~)
    Delete(axis~, at~, count~, across~) => Insert(axis~, at~, count~, across~)
  }
}

///|
pub fn LinesReply::of_json(j : Json) -> Result[LinesReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let edit = match o.get("edit") {
    Some(e) =>
      match parse_line_edit(e) {
        Ok(e) => e
        Err(m) => return Err("edit: " + m)
      }
    None => return Err("edit が無い")
  }
  let changed = match reply_int(o, "changed") {
    Ok(n) => n
    Err(m) => return Err(m)
  }
  let comments_removed = match
    list_of(o, "comments_removed", id_of_json("comments_removed")) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
  }
  let back = reverse_line_edit(edit)
  let undo = match o.get("undo") {
    // undo の無いのは、戻せない削除だけ
    Some(Null) if edit is Delete(..) => None
    Some(Null) => return Err("挿入の返事に undo が無い")
    Some(u) =>
      match
        parse_rows_body(u, (at, count) => {
          match back {
            Insert(axis~, across~, ..) => Insert(axis~, at~, count~, across~)
            Delete(axis~, across~, ..) => Delete(axis~, at~, count~, across~)
          }
        }) {
        Ok(b) => Some(b)
        Err(m) => return Err("undo: " + m)
      }
    None => return Err("undo が無い")
  }
  let undo_blocked = match o.get("undo_blocked") {
    None => None
    Some(String(w)) => Some(w)
    Some(_) => return Err("undo_blocked が文字でない")
  }
  let restored = match o.get("restored") {
    None => None
    Some(Object(r)) => {
      let comments = match
        list_of(r, "comments", id_of_json("restored.comments")) {
        Ok(l) => l
        Err(m) => return Err(m)
      }
      let skipped = match list_of(r, "skipped", RestoreSkip::of_json) {
        Ok(l) => l
        Err(m) => return Err(m)
      }
      Some({ comments, skipped, })
    }
    Some(_) => return Err("restored がオブジェクトでない")
  }
  guard layout_of(j) is Some(layout) else { return Err("same_rows が無い") }
  Ok({
    version,
    sheet,
    edit,
    changed,
    comments_removed,
    circular,
    undo,
    undo_blocked,
    restored,
    layout,
  })
}

///|
/// 行か列の、続く範囲と、その隠れ。
#derive(Eq, Debug)
pub(all) struct HiddenSpan {
  at : Int32
  count : Int32
  hidden : Bool
}

///|
fn HiddenSpan::fields(self : HiddenSpan) -> Map[String, Json] {
  {
    "at": Json::number(self.at.to_double()),
    "count": Json::number(self.count.to_double()),
    "hidden": Json::boolean(self.hidden),
  }
}

///|
fn HiddenSpan::of_json(j : Json) -> Result[HiddenSpan, String] {
  match j {
    Object(
      {
        "at": Number(at, ..),
        "count": Number(count, ..),
        "hidden": True
        | False as h,
        ..
      },
    ) => Ok({ at: at.to_int(), count: count.to_int(), hidden: h is True, })
    _ => Err("隠れの範囲を読めない")
  }
}

///|
/// POST /api/rows/hidden と /api/cols/hidden の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "axis": "rows"|"cols", "at", "count", "hidden", "before": [{"at", "count", "hidden", "expect"}],
/// "skipped": [{"at", "count", "hidden"}], "changed", "circular"}`。
/// before は替える前の隠れを、同じ値が続く範囲ごとにまとめたもの。expect は書いた後の隠れ（本文の hidden）で、元に戻すは
/// before を 1 つずつ本文（undo_bodies）にして送る。skipped は、本文の expect と違ったので書かなかった範囲の今の隠れ。
#derive(Eq, Debug)
pub(all) struct HiddenReply {
  version : Int32
  sheet : String
  axis : @core.Axis
  at : Int32
  count : Int32
  hidden : Bool
  before : Array[HiddenSpan]
  skipped : Array[HiddenSpan]
  changed : Int32
  circular : Json
}

///|
pub fn HiddenReply::to_json(self : HiddenReply) -> Json {
  {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "axis": Json::string(axis_name(self.axis)),
    "at": Json::number(self.at.to_double()),
    "count": Json::number(self.count.to_double()),
    "hidden": Json::boolean(self.hidden),
    "before": Json::array(
      self.before.map(b => {
        let o = b.fields()
        o["expect"] = Json::boolean(self.hidden)
        Json::object(o)
      }),
    ),
    "skipped": Json::array(self.skipped.map(s => Json::object(s.fields()))),
    "changed": Json::number(self.changed.to_double()),
    "circular": self.circular,
  }
}

///|
pub fn HiddenReply::of_json(j : Json) -> Result[HiddenReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("axis") is Some(String(a)) && axis_of_name(a) is Some(axis) else {
    return Err("axis が rows か cols でない")
  }
  guard o.get("hidden") is Some(True | False as h) else {
    return Err("hidden が真偽値でない")
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let at = match reply_int(o, "at") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let count = match reply_int(o, "count") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let changed = match reply_int(o, "changed") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let before = match list_of(o, "before", HiddenSpan::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skipped = match list_of(o, "skipped", HiddenSpan::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({
    version,
    sheet,
    axis,
    at,
    count,
    hidden: h is True,
    before,
    skipped,
    changed,
    circular,
  })
}

///|
/// 元に戻す本文。before を 1 つずつ、書いた後の隠れを expect にして送る。base は返事の版。
pub fn HiddenReply::undo_bodies(self : HiddenReply) -> Array[HiddenBody] {
  self.before.map(b => {
    sheet: self.sheet,
    axis: self.axis,
    at: b.at,
    count: b.count,
    hidden: b.hidden,
    expect: Some(self.hidden),
    base: Some(self.version),
  })
}

///|
/// 大きさを書かなかった理由。
#derive(Eq, Debug)
pub(all) enum SizeSkipWhy {
  /// 本文の expect と今の大きさが違う
  Changed
  /// expect の無い fit で、今の高さが手で決めた高さ
  Custom
}

///|
/// 大きさを書かなかった範囲と、その今の大きさ（None は既定）。
#derive(Eq, Debug)
pub(all) struct SizeSkip {
  at : Int32
  count : Int32
  size : Double?
  why : SizeSkipWhy
}

///|
/// 範囲が 1 つの大きさの本文の、範囲と書いた大きさ（None は既定）。
#derive(Eq, Debug)
pub(all) struct SizeSingle {
  at : Int32
  count : Int32
  size : Double?
}

///|
/// POST /api/rows/height と /api/cols/width の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "axis", "at"?, "count"?, "size"?, "before": [SizeSpan の項目の形], "skipped": [{"at", "count",
/// "height" か "width", "why": "changed"|"custom"}]}`。at、count、size は範囲が 1 つの本文だけに付ける。
/// before は替える前の大きさを範囲ごとにまとめ、expect に書いた後の大きさを持つ。元に戻すは before を範囲の並びにして
/// 1 つの本文（undo_body）で送る。
#derive(Eq, Debug)
pub(all) struct SizeReply {
  version : Int32
  sheet : String
  axis : @core.Axis
  /// 範囲が 1 つの本文の範囲と書いた大きさ
  single : SizeSingle?
  before : Array[SizeSpan]
  skipped : Array[SizeSkip]
}

///|
pub fn SizeReply::to_json(self : SizeReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "axis": Json::string(axis_name(self.axis)),
    "before": Json::array(
      self.before.map(b => {
        let io : Map[String, Json] = Map([])
        b.write_into(io, self.axis)
        Json::object(io)
      }),
    ),
    "skipped": Json::array(
      self.skipped.map(s => {
        let io : Map[String, Json] = {
          "at": Json::number(s.at.to_double()),
          "count": Json::number(s.count.to_double()),
          "why": Json::string(
            match s.why {
              Changed => "changed"
              Custom => "custom"
            },
          ),
        }
        io[size_key(self.axis)] = size_json(s.size)
        Json::object(io)
      }),
    ),
  }
  if self.single is Some({ at, count, size, }) {
    o["at"] = Json::number(at.to_double())
    o["count"] = Json::number(count.to_double())
    o["size"] = size_json(size)
  }
  Json::object(o)
}

///|
pub fn SizeReply::of_json(j : Json) -> Result[SizeReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("axis") is Some(String(a)) && axis_of_name(a) is Some(axis) else {
    return Err("axis が rows か cols でない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let size_of = (v : Json?) => {
    match v {
      Some(Null) => Ok(None)
      Some(Number(n, ..)) => Ok(Some(n))
      _ => Err("大きさが数か null でない")
    }
  }
  let single = match (o.get("at"), o.get("count")) {
    (None, None) => None
    (Some(Number(at, ..)), Some(Number(count, ..))) =>
      match size_of(o.get("size")) {
        Ok(size) => Some({ at: at.to_int(), count: count.to_int(), size, })
        Err(m) => return Err("size: " + m)
      }
    _ => return Err("at と count が数でない")
  }
  let before = match
    list_of(o, "before", b => {
      match b {
        Object(bo) => parse_size_span(bo, axis).map_err(m => "before: " + m)
        _ => Err("before の項目がオブジェクトでない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skip_of = (s : Json) => {
    match s {
      Object(
        {
          "at": Number(at, ..),
          "count": Number(count, ..),
          "why": String(w),
          ..
        } as so,
      ) => {
        let why = match w {
          "changed" => SizeSkipWhy::Changed
          "custom" => Custom
          _ => return Err("skipped の why を読めない: " + w)
        }
        size_of(so.get(size_key(axis))).map(size => {
          at: at.to_int(),
          count: count.to_int(),
          size,
          why,
        })
      }
      _ => Err("skipped の項目を読めない")
    }
  }
  let skipped = match list_of(o, "skipped", skip_of) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ version, sheet, axis, single, before, skipped, })
}

///|
/// 元に戻す本文。before を範囲の並びにした 1 つの本文で、base は返事の版。before が空なら None。
pub fn SizeReply::undo_body(self : SizeReply) -> SizeBody? {
  if self.before.is_empty() {
    return None
  }
  Some({
    sheet: self.sheet,
    axis: self.axis,
    spans: self.before,
    base: Some(self.version),
  })
}
