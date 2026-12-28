///|
/// 軸の名前（JSON と口の path に書く `rows` か `cols`）。
pub fn axis_name(axis : @core.Axis) -> String {
  match axis {
    Rows => "rows"
    Cols => "cols"
  }
}

///|
/// axis_name の逆。"rows" と "cols" のほかは None。
pub fn axis_of_name(name : String) -> @core.Axis? {
  match name {
    "rows" => Some(Rows)
    "cols" => Some(Cols)
    _ => None
  }
}

///|
/// 行か列の編集の JSON の形。`{"axis": "rows"|"cols", "kind": "insert"|"delete", "at": 0 から数えた行か列, "count": 数,
/// "across"?: {"first", "last"}}`。across はセルの挿入と削除（帯の編集）だけが持ち、ずらす帯の直交する幅
/// （行の編集なら列、列の編集なら行。0 から数え、両端を含む）。無ければ行全体か列全体。
/// サーバーの SSE（event: rows）と、画面が読む形を 1 つにするため、ここに置く。
pub fn line_edit_json(edit : @core.LineEdit) -> Json {
  let (kind, axis, at, count) = match edit {
    Insert(axis~, at~, count~, ..) => ("insert", axis, at, count)
    Delete(axis~, at~, count~, ..) => ("delete", axis, at, count)
  }
  let o : Map[String, Json] = {
    "axis": Json::string(axis_name(axis)),
    "kind": Json::string(kind),
    "at": Json::number(at.to_double()),
    "count": Json::number(count.to_double()),
  }
  if across_json(edit.across()) is Some(a) {
    o["across"] = a
  }
  Json::object(o)
}

///|
fn across_json(a : @core.Across) -> Json? {
  match a {
    Whole => None
    Band(first~, last~) =>
      Some({
        "first": Json::number(first.to_double()),
        "last": Json::number(last.to_double()),
      })
  }
}

///|
/// 本文の across を読む。無ければ Whole。
fn parse_across(o : Map[String, Json]) -> Result[@core.Across, String] {
  match o.get("across") {
    None | Some(Null) => Ok(Whole)
    Some(Object(a)) =>
      match (int_field(a, "first"), int_field(a, "last")) {
        (Some(first), Some(last)) => Ok(Band(first~, last~))
        _ =>
          Err(
            "across に {\"first\", \"last\"}（0 以上の整数）を書く",
          )
      }
    Some(_) =>
      Err("across に {\"first\", \"last\"}（0 以上の整数）を書く")
  }
}

///|
fn with_across(edit : @core.LineEdit, across : @core.Across) -> @core.LineEdit {
  match edit {
    Insert(axis~, at~, count~, ..) => Insert(axis~, at~, count~, across~)
    Delete(axis~, at~, count~, ..) => Delete(axis~, at~, count~, across~)
  }
}

///|
/// line_edit_json の形を読む。axis が無ければ rows。位置と数が範囲の外なら Err（LineEdit::check と同じ決まり）。
pub fn parse_line_edit(j : Json) -> Result[@core.LineEdit, String] {
  guard j is Object(o) else {
    return Err(
      "行か列の編集は {\"axis\"?, \"kind\", \"at\", \"count\"} のオブジェクトで書く",
    )
  }
  let axis : @core.Axis = match o.get("axis") {
    None => Rows
    Some(String(a)) if axis_of_name(a) is Some(axis) => axis
    _ => return Err("axis に rows か cols を書く")
  }
  let across = match parse_across(o) {
    Ok(a) => a
    Err(m) => return Err(m)
  }
  let edit : @core.LineEdit = match
    (o.get("kind"), int_field(o, "at"), int_field(o, "count")) {
    (Some(String("insert")), Some(at), Some(count)) =>
      Insert(axis~, at~, count~, across~)
    (Some(String("delete")), Some(at), Some(count)) =>
      Delete(axis~, at~, count~, across~)
    (Some(String("insert" | "delete")), _, _) =>
      return Err("at と count に 0 以上の整数を書く")
    _ => return Err("kind に insert か delete を書く")
  }
  match edit.check() {
    Ok(_) => Ok(edit)
    Err(_) =>
      Err(
        "範囲が外れている（at は 0 から、count は 1 以上で、シートの行か列の数まで）",
      )
  }
}

///|
/// 整数の欄。小数と負の数は None。
fn int_field(o : Map[String, Json], key : String) -> Int32? {
  guard o.get(key) is Some(Number(n, ..)) else { return None }
  let i = n.to_int()
  if i.to_double() == n && i >= 0 {
    Some(i)
  } else {
    None
  }
}

///|
/// POST /api/rows/insert、/api/rows/delete、/api/cols/insert、/api/cols/delete の本文。
/// `{"sheet": シートの名前, "at": 0 から数えた行か列, "count": 数, "across"?: {"first", "last"}, "base"?: 読んだ版,
/// "deleted"?: 削除の版, "drop_comments"?: true}`。across はセルの挿入と削除を元に戻す本文が持つ（line_edit_json と同じ形）。
/// 行か列か、挿入か削除かは口で決まる。deleted は、削除の返事の undo が持つ、元に戻す削除の版（挿入の口だけで読む）。
/// drop_comments は削除の口だけで読む（parse_drop_comments）。
#derive(Eq, Debug)
pub(all) struct RowsBody {
  sheet : String
  edit : @core.LineEdit
  base : Int32?
  deleted : Int32?
  /// エージェントの削除で、範囲が全部消える解決していないコメントがあっても、断らずにコメントごと消す
  drop_comments : Bool
}

///|
/// 本文の JSON。送る先は line_route(self.edit)。
pub fn RowsBody::to_json(self : RowsBody) -> Json {
  let (at, count) = match self.edit {
    Insert(at~, count~, ..) | Delete(at~, count~, ..) => (at, count)
  }
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::number(at.to_double()),
    "count": Json::number(count.to_double()),
  }
  if across_json(self.edit.across()) is Some(a) {
    o["across"] = a
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.deleted is Some(d) {
    o["deleted"] = Json::number(d.to_double())
  }
  if self.drop_comments {
    o["drop_comments"] = Json::boolean(true)
  }
  Json::object(o)
}

///|
/// make は、口で決まる編集の作り方（0 から数えた行か列と数から LineEdit）。
pub fn parse_rows_body(
  j : Json,
  make : (Int32, Int32) -> @core.LineEdit,
) -> Result[RowsBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  let count = match o.get("count") {
    None => Some(1)
    Some(_) => int_field(o, "count")
  }
  guard int_field(o, "at") is Some(at) && count is Some(count) else {
    return Err("at と count に 0 以上の整数を書く")
  }
  let edit = match parse_across(o) {
    Ok(across) => with_across(make(at, count), across)
    Err(m) => return Err(m)
  }
  guard edit.check() is Ok(_) else {
    return Err(
      "範囲が外れている（at は 0 から、count は 1 以上で、シートの行か列の数まで）",
    )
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
  let deleted = match (o.get("deleted"), edit) {
    (None | Some(Null), _) => None
    (Some(_), Delete(..)) =>
      return Err(
        "deleted は挿入の口（削除を元に戻す）だけに書く",
      )
    (Some(_), Insert(..)) =>
      match (int_field(o, "deleted"), base) {
        (Some(d), Some(_)) => Some(d)
        (Some(_), None) =>
          return Err("deleted を書くときは base も書く")
        (None, _) =>
          return Err("deleted に削除の版（0 以上の整数）を書く")
      }
  }
  let drop_comments = match parse_drop_comments(o, edit is Delete(..)) {
    Ok(d) => d
    Err(m) => return Err(m)
  }
  Ok({ sheet, edit, base, deleted, drop_comments, })
}

///|
/// 本文の drop_comments（行と列とセルの削除の口だけが読む）。無ければ偽。挿入の口に書くか、真偽値でなければ断る。
fn parse_drop_comments(
  o : Map[String, Json],
  deleting : Bool,
) -> Result[Bool, String] {
  match o.get("drop_comments") {
    None | Some(Null) => Ok(false)
    Some(_) if !deleting => Err("drop_comments は削除の口だけに書く")
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    Some(_) => Err("drop_comments は true か false で書く")
  }
}

///|
/// 0 から数えた位置と数から、この操作の軸 axis の行か列の編集（範囲は行か列の全体）を作る関数。
pub fn LineOp::line_edit(
  self : LineOp,
  axis : @core.Axis,
) -> (Int32, Int32) -> @core.LineEdit {
  match self {
    Insert => (at, count) => Insert(axis~, at~, count~, across=Whole)
    Delete => (at, count) => Delete(axis~, at~, count~, across=Whole)
  }
}

///|
/// 行か列の編集の口。
pub fn line_route(edit : @core.LineEdit) -> Route {
  match edit {
    Insert(axis~, ..) => Lines(axis, Insert)
    Delete(axis~, ..) => Lines(axis, Delete)
  }
}

///|
/// 行と列の編集、セルの挿入と削除を、範囲の形の決まりで断るときの文。サーバーの口の返事の文（CLI もそれをそのまま出す）を、ここだけで決める。
/// 編集が断らない誤りは None。
/// FIXME: 結合、配列、フィルターの文は Excel の文言に寄せたが、Excel の実機の文言とどの範囲を断るかを確かめていない
pub fn line_edit_refusal(e : @core.ModelError) -> String? {
  match e {
    SplitsArray(at, range) =>
      Some(
        "配列の一部を変更することはできません（\{at} の配列数式の範囲 \{range.to_a1()}）",
      )
    SplitsMerge(sheet, range) =>
      Some(
        "結合したセルの一部を変更することはできません（\{sheet} の結合 \{range.to_a1()}）",
      )
    SplitsSpill(at, range) =>
      Some(
        "こぼれる式の範囲の一部だけを動かせません（\{at} の式がこぼれた範囲 \{range.to_a1()}）",
      )
    SplitsFilter(sheet, range) =>
      Some(
        "フィルター範囲の一部のセルだけを移動しようとしているため、この操作はできません（\{sheet} のフィルター \{range.to_a1()}）",
      )
    UnreadableFormula(place, formula) =>
      Some(
        "式を読めないので、参照をずらせない: \{place} の =\{formula}",
      )
    OutOfBounds(m) =>
      Some("値のあるセルがシートの端の外に出る: \{m}")
    // 表の動かし方（@core.Table::after_edit）が断った理由。xlsx の確かめ（Book::check_line_edit）が先に同じ理由で断る
    InvalidTable(name, why) =>
      Some("表 \{name} は、この編集で動かせない: \{why}")
    OverlappingMerge(_, _)
    | OverlappingColumns(_, _)
    | InvalidSheetName(_)
    | DuplicateSheetName(_)
    | DuplicateDefinedName(_)
    | EmptyRanges
    | NoSheet(_)
    | LastVisibleSheet(_)
    | StaleSheetPosition(_, _)
    | SheetPositionOutOfRange(_)
    | OverlappingValidation(_, _)
    | NoRule(_) => None
  }
}

///|
/// POST /api/cells/insert と /api/cells/delete の本文。`{"sheet", "range": "A3:B4", "shift": "down"|"right"|"up"|"left", "base"?,
/// "drop_comments"?: true}`。drop_comments は削除の口だけで読み、意味は RowsBody と同じ。
/// 挿入の口は down か right、削除の口は up か left。編集は @core.LineEdit::cells(range, shift) で、行か列の編集を
/// range の帯に限ったもの。返事と undo は行と列の口と同じ形（undo は across を持つ本文で /api/rows/* か /api/cols/* へ送る）。
pub(all) struct CellsBody {
  sheet : String
  range : @core.Range
  shift : @core.CellShift
  base : Int32?
  /// RowsBody の drop_comments と同じ
  drop_comments : Bool
}

///|
/// 本文が指す編集。
pub fn CellsBody::edit(self : CellsBody) -> @core.LineEdit {
  @core.LineEdit::cells(self.range, self.shift)
}

///|
/// 向きの綴り（本文と CLI の --shift）。
pub fn shift_name(shift : @core.CellShift) -> String {
  match shift {
    Down => "down"
    Right => "right"
    Up => "up"
    Left => "left"
  }
}

///|
/// shift_name の逆。挿入なら down か right、削除なら up か left だけを読む。
pub fn parse_shift(
  text : String,
  op : LineOp,
) -> Result[@core.CellShift, String] {
  match (text, op) {
    ("down", Insert) => Ok(Down)
    ("right", Insert) => Ok(Right)
    ("up", Delete) => Ok(Up)
    ("left", Delete) => Ok(Left)
    (_, Insert) => Err("挿入の shift は down か right")
    (_, Delete) => Err("削除の shift は up か left")
  }
}

///|
/// セルをずらす向きが、挿入（下か右へ押す）か削除（上か左へ詰める）か。
pub fn LineOp::of_shift(shift : @core.CellShift) -> LineOp {
  match shift {
    Down | Right => Insert
    Up | Left => Delete
  }
}

///|
/// 本文の JSON。送る先は ShiftCells の口。
pub fn CellsBody::to_json(self : CellsBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "shift": Json::string(shift_name(self.shift)),
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.drop_comments {
    o["drop_comments"] = Json::boolean(true)
  }
  Json::object(o)
}

///|
/// セルの挿入か削除（op）の本文を読む。範囲がシートの外か、挿入が値を端の外へ押し出すかは、ここでなく当てるときに断る。
pub fn parse_cells_body(j : Json, op : LineOp) -> Result[CellsBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  // 番地は Excel と同じく小文字でも受ける（/api/move と /api/sort の本文と同じ）
  guard o.get("range") is Some(String(text)) &&
    @core.Range::parse(text.to_upper()) is Some(range) else {
    return Err("range にセルの範囲（A3:B4 の形）を書く")
  }
  guard o.get("shift") is Some(String(s)) else {
    return Err(
      match op {
        Insert => "shift に down か right を書く"
        Delete => "shift に up か left を書く"
      },
    )
  }
  let shift = match parse_shift(s, op) {
    Ok(x) => x
    Err(m) => return Err(m)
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
  let drop_comments = match parse_drop_comments(o, op is Delete) {
    Ok(d) => d
    Err(m) => return Err(m)
  }
  let body = { sheet, range, shift, base, drop_comments, }
  guard body.edit().check() is Ok(_) else {
    return Err("範囲がシートの外にある")
  }
  Ok(body)
}
