///|
/// 打つ先のセルの中身（/api/cell の返事）。選び直すたびに Loading に戻し、seq を増やす。
/// 届く前と読めなかったときは、中身、規則、書式、メモを持たない（Loaded の中にだけある）。読めなかったセルを空のセルとして
/// 扱うと、F2 → Enter が中身を知らずに空を送って式を消す。
priv struct CellLoad {
  /// 選び直すたびに増やす。古い /api/cell の返事を捨てるのに使う。
  mut seq : Int32
  mut state : CellState
  /// 選んでから規則が変わり、規則が古いかもしれない。確定のときに確かめる。待っている間に変わったときも、
  /// 届く返事が変わる前に読んだ規則かもしれないので、届いた後も残す
  mut rule_stale : Bool
}

///|
priv enum CellState {
  /// 返事を待っている。follow なら、届いたら選んだセルのリンクを開く（⌘-クリックで選んだ）
  Loading(follow~ : Bool)
  Loaded(CellInfo)
  /// 返事が 200 でなかった。中身は分からない。中身からの編集（F2、数式バーに打つ）を始めたら、待つ印のまま読み直す
  Failed
}

///|
/// 届いた中身（返事が 200 のときだけ作る）。
priv struct CellInfo {
  /// 数式バーに出す中身（/api/cell の input）。確定と ▼ で選んだ値は、取り直すまでの間ここに先に入れる
  mut input : String
  /// 入力規則（/api/cell の validation）。規則の無いセルは None
  rule : CellRule?
  /// 書式（/api/cell の format）
  mut format : @view.FormatShown?
  /// xlsx のメモ（/api/cell の note）
  mut note : NoteAt?
}

///|
fn CellLoad::new() -> CellLoad {
  { seq: 0, state: Loading(follow=false), rule_stale: false, }
}

///|
/// 選び直した。前の中身を捨てて待ち、返事に付ける番号を返す。
fn CellLoad::start(self : CellLoad) -> Int32 {
  self.seq += 1
  self.state = Loading(follow=false)
  self.rule_stale = false
  self.seq
}

///|
/// 待っている返事が届いたら、選んだセルのリンクを開く印を立てる（⌘-クリック）。届いた後なら何もしない。
fn CellLoad::follow_on_arrival(self : CellLoad) -> Unit {
  if self.state is Loading(..) {
    self.state = Loading(follow=true)
  }
}

///|
/// 返事を受け取ったか。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Arrival {
  /// 選び直した後の、古い返事か、もう受け取った返事。捨てる
  Stale
  /// 受け取った。follow なら、選んだセルのリンクを開く
  Arrived(follow~ : Bool)
}

///|
/// 番号 seq の返事 info が届いた。新しければ Loaded にする。
fn CellLoad::arrive(self : CellLoad, seq : Int32, info : CellInfo) -> Arrival {
  guard seq == self.seq && self.state is Loading(follow~) else { return Stale }
  self.state = Loaded(info)
  Arrived(follow~)
}

///|
/// 届いた中身。待っている間と読めなかったときは None。
fn CellLoad::info(self : CellLoad) -> CellInfo? {
  match self.state {
    Loaded(info) => Some(info)
    Loading(..) | Failed => None
  }
}

///|
/// 番号 seq の返事を、今の打つ先の分として受けてよいなら、届いた中身。選び直した後か、まだ届いていなければ None。
/// /api/cell を取り直す返事（書式）が、選び直した後のセルの中身を書き換えないために使う。
fn CellLoad::current(self : CellLoad, seq : Int32) -> CellInfo? {
  guard seq == self.seq else { return None }
  self.info()
}

///|
/// 数式バーに出す中身。待っている間と読めなかったときは空（前のセルの中身を出したまま打たせない）。
fn CellLoad::input(self : CellLoad) -> String {
  self.info().map(i => i.input).unwrap_or("")
}

///|
fn CellLoad::format(self : CellLoad) -> @view.FormatShown? {
  self.info().bind(i => i.format)
}

///|
fn CellLoad::note(self : CellLoad) -> NoteAt? {
  self.info().bind(i => i.note)
}

///|
fn CellLoad::rule(self : CellLoad) -> CellRule? {
  self.info().bind(i => i.rule)
}

///|
/// 確定する値を、書く前にサーバーで確かめるか。規則が掛かっているか、まだ分からない（届く前に打った、編集の間に規則が変わった）とき。
fn CellLoad::needs_check(self : CellLoad) -> Bool {
  match self.state {
    Loading(..) | Failed => true
    Loaded(i) => i.rule is Some(_) || self.rule_stale
  }
}

///|
/// 編集の間に規則が変わった。確定のときに確かめる印を立てる。
fn CellLoad::rules_changed(self : CellLoad) -> Unit {
  self.rule_stale = true
}

///|
/// 番号 seq の返事が 200 でなかった。新しければ Failed にする。読めなかったセルのリンクは開かない。
fn CellLoad::fail(self : CellLoad, seq : Int32) -> Arrival {
  guard seq == self.seq && self.state is Loading(..) else { return Stale }
  self.state = Failed
  Arrived(follow=false)
}

///|
/// 中身を読めなかったか（待っているか、読めていれば偽）。
fn CellLoad::is_unread(self : CellLoad) -> Bool {
  self.state is Failed
}
