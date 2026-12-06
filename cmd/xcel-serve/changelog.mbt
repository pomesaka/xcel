///|
/// 書き手の 1 人（人か、エージェント）の変更の記録。人の記録は GET /api/changes で、エージェントの記録は
/// GET /api/agent-changes で相手に見せる。2 つは同じ決まりで、書き手の向きだけが逆。
/// - セルは、最初に書く直前の中身を before に残す（2 回目からは最初の before のまま。track）。最後に書いた書き込みの版も
///   残し、画面と changes の読み手は同じ版のセルを 1 回の書き込みとしてまとめる
/// - 今の中身が before に戻ったセル（書いてから元に戻した）は一覧に出さない（pending_changes）。削除と移動を
///   元に戻した後は記録からも捨てる（drop_undone）
/// - 相手が上書きしたセルは外れる（forget。人の中身が残っているかでなく、最後に書いたのが誰かで決める）
/// - 消した行、列、セルの帯は removed に入れ、行の編集とシートの編集には両方の記録を同じに合わせる
priv struct ChangeLog {
  /// 書いたセルの、最初に書く直前の中身と、最後に書いた版
  cells : Map[@calc.CellKey, Tracked]
  /// 消した行、列、セルの帯。古いものから並ぶ。記録を消すと空になり、削除を元に戻すとその件が消える
  removed : Array[Removal]
}

///|
/// 記録の 1 セル。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Tracked {
  /// 記録を消してから最初に書く直前の中身
  before : @view.Entry
  /// このセルを最後に書いた書き込みが上げた後の版（Edits.version）。1 回の書き込みで版はちょうど 1 上がるので、
  /// 同じ版のセルは 1 回の書き込みで変わった。削除の Removal.version と同じ数え方
  version : Int32
}

///|
fn ChangeLog::new() -> ChangeLog {
  { cells: Map([]), removed: [], }
}

///|
/// 記録を消す（changes の clear と、画面の「見た」）。
fn ChangeLog::clear(self : ChangeLog) -> Unit {
  self.cells.clear()
  self.removed.clear()
}

///|
/// 書き手。x-xcel-client の名乗りが空なら CLI（エージェント）、空でなければ画面（人）。
priv enum Writer {
  Human
  Agent
}

///|
fn writer_of(client : String) -> Writer {
  if client == "" {
    Agent
  } else {
    Human
  }
}

///|
/// 書き手 client の（自分の記録, 相手の記録）。書いたセルは自分の記録に入れ、相手の記録から外す。
fn Edits::logs(self : Edits, client : String) -> (ChangeLog, ChangeLog) {
  match writer_of(client) {
    Human => (self.human, self.agent)
    Agent => (self.agent, self.human)
  }
}

///|
/// 書き手 client がセル key を書いた。相手の記録から外し（値が同じでも外す。最後に書いたのが誰かで決める）、
/// 中身が変わったなら（changed）自分の記録に書く直前の中身 before と、書き込みが上げる版 version を残す。
/// 1 つのセルは、最後に書いた書き手の記録だけにある。
fn Edits::wrote(
  self : Edits,
  client : String,
  key : @calc.CellKey,
  before : @view.Entry,
  changed~ : Bool,
  version~ : Int32,
) -> Unit {
  let (mine, theirs) = self.logs(client)
  theirs.cells.remove(key)
  if changed {
    mine.track(key, before, version~)
  }
}

///|
/// 両方の記録。行の編集、シートの編集、元に戻した後の掃除のように、書き手に関わらず同じに合わせるときに使う。
fn Edits::both_logs(self : Edits) -> Array[ChangeLog] {
  [self.human, self.agent]
}
