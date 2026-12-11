///|
/// 変更の記録（changes）に残す、書く前の中身。式は必ず式の種類を持ち、値は持たない（中身と種類を別々に持つと、
/// 値に種類が付く、式に種類が無い、という組が作れてしまう）。JSON は before（Entry の形）と、式のときの before_kind。
#derive(Eq, Debug)
pub(all) enum RecordedEntry {
  Value(@core.Value)
  /// 先頭の "=" を除いた式の文字と、式の種類
  Formula(String, FormulaKindRead)
}

///|
/// セルの今の中身を記録の形にする。
pub fn RecordedEntry::of_cell(cell : @core.Cell?) -> RecordedEntry {
  match cell {
    Some({ formula: Some(f), .. }) =>
      Formula(
        @formula.display_formula(f.text),
        match f.kind {
          Normal => Normal
          Spill(_) => Spill
          Array(_) => Array
        },
      )
    Some(c) => Value(c.value)
    None => Value(Empty)
  }
}

///|
/// 綴りだけが変わった式の、変わる前の記録。式の種類は今のセル cell と同じ（cell に式が無ければ普通の式）。
pub fn RecordedEntry::respelled(
  text : String,
  cell : @core.Cell?,
) -> RecordedEntry {
  Formula(
    @formula.display_formula(text),
    kind_read_of_cell(cell).unwrap_or(Normal),
  )
}

///|
/// 書き込みと比べる中身（種類を除く）。
pub fn RecordedEntry::entry(self : RecordedEntry) -> Entry {
  match self {
    Value(v) => Value(v)
    Formula(f, _) => Formula(f)
  }
}

///|
/// 式の種類。値なら None。
pub fn RecordedEntry::kind(self : RecordedEntry) -> FormulaKindRead? {
  match self {
    Value(_) => None
    Formula(_, k) => Some(k)
  }
}

///|
/// changes の項目 o に before と before_kind を書く。
pub fn RecordedEntry::write_json(
  self : RecordedEntry,
  o : Map[String, Json],
) -> Unit {
  o["before"] = self.entry().to_json()
  if self.kind() is Some(k) {
    o["before_kind"] = k.to_json()
  }
}

///|
/// changes の項目の before と before_kind を読む。before_kind の無い式（before_kind を返す前のサーバー）は普通の式とする。
pub fn RecordedEntry::of_json(
  before : Json?,
  before_kind : Json?,
) -> Result[RecordedEntry, String] {
  match before.map(entry_of_json) {
    Some(Ok(Value(v))) => Ok(Value(v))
    Some(Ok(Formula(f))) =>
      Ok(Formula(f, before_kind.bind(kind_read_of_json).unwrap_or(Normal)))
    Some(Err(m)) => Err(m)
    None => Err("before が無い")
  }
}

///|
/// 記録のセルを変えた操作の種類（changes の op と styled）。一覧から元に戻せるのは、値だけを書いた SetCells（styled が偽）だけ。
/// 範囲の移動と並べ替えは別のセルも動かし、行の編集と列の名前の変更は set で書き戻すと別の変更になり、書式は set で戻らない。
#derive(Eq, Debug)
pub(all) enum WriteOp {
  /// POST /api/set の書き込み。styled は、書き込みでセルの書式（打った形が表す表示の形式など）が変わったか
  SetCells(styled~ : Bool)
  /// 範囲の移動で変わったセル（動いた先、元のセル、綴りの変わった式）
  Move
  /// 並べ替えで変わったセル
  Sort
  /// 行と列の挿入と削除で記録に入るセル（参照が消えた式、表に足した列の見出し）
  Lines
  /// 表の見出しを書いて列の名前が変わり、綴りの変わった式
  Rename
}

///|
/// 記録にある操作 self の後に next でもう一度変えたときの操作。SetCells の後の SetCells は SetCells で、styled は一度でも真なら真。
/// SetCells でない操作が一度でもあれば、その後の SetCells では SetCells に戻らない（元に戻すと、その操作の前の中身へ書き戻すことになる）。
pub fn WriteOp::then(self : WriteOp, next : WriteOp) -> WriteOp {
  match (self, next) {
    (SetCells(styled=a), SetCells(styled=b)) => SetCells(styled=a || b)
    (_, SetCells(_)) => self
    (_, _) => next
  }
}

///|
/// 一覧から set で元に戻せる操作か。
pub fn WriteOp::revertible(self : WriteOp) -> Bool {
  self is SetCells(styled=false)
}

///|
/// changes の項目 o に op と styled を書く。
pub fn WriteOp::write_json(self : WriteOp, o : Map[String, Json]) -> Unit {
  let (name, styled) = match self {
    SetCells(styled~) => ("set", styled)
    Move => ("move", false)
    Sort => ("sort", false)
    Lines => ("lines", false)
    Rename => ("rename", false)
  }
  o["op"] = Json::string(name)
  o["styled"] = Json::boolean(styled)
}

///|
/// changes の項目の op と styled を読む。無いか読めなければ None（ChangedCell::of_json が読めない返事にする）。
pub fn WriteOp::of_json(op : Json?, styled : Json?) -> WriteOp? {
  match op {
    Some(String("set")) =>
      match styled {
        Some(True) => Some(SetCells(styled=true))
        Some(False) => Some(SetCells(styled=false))
        _ => None
      }
    Some(String("move")) => Some(Move)
    Some(String("sort")) => Some(Sort)
    Some(String("lines")) => Some(Lines)
    Some(String("rename")) => Some(Rename)
    _ => None
  }
}
