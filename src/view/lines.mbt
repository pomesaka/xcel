///|
/// 軸の名前（JSON と口の path に書く `rows` か `cols`）。
pub fn axis_name(axis : @core.Axis) -> String {
  match axis {
    Rows => "rows"
    Cols => "cols"
  }
}

///|
/// 行か列の編集の JSON の形。`{"axis": "rows"|"cols", "kind": "insert"|"delete", "at": 0 から数えた行か列, "count": 数}`。
/// サーバーの SSE（event: rows）と、画面が読む形を 1 つにするため、ここに置く。
pub fn line_edit_json(edit : @core.LineEdit) -> Json {
  let (kind, axis, at, count) = match edit {
    Insert(axis~, at~, count~, ..) => ("insert", axis, at, count)
    Delete(axis~, at~, count~, ..) => ("delete", axis, at, count)
  }
  {
    "axis": Json::string(axis_name(axis)),
    "kind": Json::string(kind),
    "at": Json::number(at.to_double()),
    "count": Json::number(count.to_double()),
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
    None | Some(String("rows")) => Rows
    Some(String("cols")) => Cols
    _ => return Err("axis に rows か cols を書く")
  }
  let edit : @core.LineEdit = match
    (o.get("kind"), int_field(o, "at"), int_field(o, "count")) {
    (Some(String("insert")), Some(at), Some(count)) =>
      Insert(axis~, at~, count~, across=Whole)
    (Some(String("delete")), Some(at), Some(count)) =>
      Delete(axis~, at~, count~, across=Whole)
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
/// `{"sheet": シートの名前, "at": 0 から数えた行か列, "count": 数, "base"?: 読んだ版, "deleted"?: 削除の版}`。
/// 行か列か、挿入か削除かは口で決まる。deleted は、削除の返事の undo が持つ、元に戻す削除の版（挿入の口だけで読む）。
pub(all) struct RowsBody {
  sheet : String
  edit : @core.LineEdit
  base : Int32?
  deleted : Int32?
}

///|
/// 本文の JSON。送る先は line_edit_path(self.edit)。
pub fn RowsBody::to_json(self : RowsBody) -> Json {
  let (at, count) = match self.edit {
    Insert(at~, count~, ..) | Delete(at~, count~, ..) => (at, count)
  }
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::number(at.to_double()),
    "count": Json::number(count.to_double()),
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.deleted is Some(d) {
    o["deleted"] = Json::number(d.to_double())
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
  let edit = make(at, count)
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
  Ok({ sheet, edit, base, deleted, })
}

///|
/// 行か列の編集を受ける口の path（`/api/rows/insert` など）。CLI が送る先と、サーバーが受ける口を
/// line_edit_route と対にして 1 か所で決める。
pub fn line_edit_path(edit : @core.LineEdit) -> String {
  let axis = axis_name(edit.axis())
  let kind = match edit {
    Insert(..) => "insert"
    Delete(..) => "delete"
  }
  "/api/\{axis}/\{kind}"
}

///|
/// 口の path から、編集の作り方（0 から数えた位置と数から LineEdit）。行か列の編集の口でなければ None。
/// line_edit_path の逆。
pub fn line_edit_route(path : String) -> ((Int32, Int32) -> @core.LineEdit)? {
  let make : Array[(Int32, Int32) -> @core.LineEdit] = [
    (at, count) => Insert(axis=Rows, at~, count~, across=Whole),
    (at, count) => Delete(axis=Rows, at~, count~, across=Whole),
    (at, count) => Insert(axis=Cols, at~, count~, across=Whole),
    (at, count) => Delete(axis=Cols, at~, count~, across=Whole),
  ]
  make.iter().find_first(m => line_edit_path(m(0, 1)) == path)
}

///|
/// 行と列の編集、セルの挿入と削除を、範囲の形の決まりで断るときの文。サーバーの口と CLI が同じ文を出すため、ここだけで決める。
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
    OverlappingMerge(_, _)
    | OverlappingColumns(_, _)
    | InvalidSheetName(_)
    | DuplicateSheetName(_)
    | DuplicateDefinedName(_)
    | EmptyRanges
    | NoSheet(_)
    | LastVisibleSheet(_)
    | OverlappingValidation(_, _)
    | NoRule(_) => None
  }
}
