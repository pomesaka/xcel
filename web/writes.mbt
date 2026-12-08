///|
/// 元に戻すか、やり直すか。
#derive(Eq, Debug)
priv enum Revert {
  Undo
  Redo
}

///|
/// 書き込みの列。返事を待つ書き込みがある間は、元に戻すとやり直すを押した順に待たせる
/// （返事の前に戻すと、1 つ前の歩を戻すため）。待たせた列が残るのは、返事を待つ書き込みがあるときだけ。
/// いくつも続けて送る書き込み（行と列の 1 歩）は、全体で 1 つと数える（sent と replied を 1 回ずつ）。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Writes {
  Idle
  /// waiting は 1 以上
  Busy(waiting~ : Int32, queued~ : Array[Revert])
}

///|
/// 書き込みを送った。
fn Writes::sent(self : Writes) -> Writes {
  match self {
    Idle => Busy(waiting=1, queued=[])
    Busy(waiting~, queued~) => Busy(waiting=waiting + 1, queued~)
  }
}

///|
/// 返事が来た（通っても断られても）。待つ数が 0 になったら、待たせていた列を押した順に全部返す。
/// 待っていないのに呼ばれたら数えない（負にすると、次の書き込みの間も元に戻すが流れる）。
fn Writes::replied(self : Writes) -> (Writes, Array[Revert]) {
  match self {
    Idle => (Idle, [])
    Busy(waiting=1, queued~) => (Idle, queued)
    Busy(waiting~, queued~) => (Busy(waiting=waiting - 1, queued~), [])
  }
}

///|
/// 元に戻すかやり直すを押した。今流すなら Some(r)、待たせたら None。
fn Writes::ask(self : Writes, r : Revert) -> (Writes, Revert?) {
  match self {
    Idle => (Idle, Some(r))
    Busy(waiting~, queued~) => (Busy(waiting~, queued=[..queued, r]), None)
  }
}

///|
/// replied が返した列を押した順に ask に通し、流すものを run に渡す。run は流した後の状態を返す
/// （送れば sent を通った Busy、送らなければ受けたまま）。送らなかったら、すぐ次を流す。
/// 送ったら、残りは ask が後ろに積み、その返事を待つ。
fn Writes::flow(
  self : Writes,
  queued : Array[Revert],
  run : (Writes, Revert) -> Writes,
) -> Writes {
  let mut w = self
  for r in queued {
    let (next, now) = w.ask(r)
    w = next
    if now is Some(r) {
      w = run(w, r)
    }
  }
  w
}

///|
/// 今の行と列の並びの版。番地のずれる event の版（layout）と、番地が今と同じ並びだった版（same_rows）。
/// 元に戻すの歩を送れるかを決める（History::pop_sendable）。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Shape {
  layout : Int32
  same_rows : Array[Int32]
}

///|
/// 番地のずれる event（rows、move、sort、sheets）が届いた。前の event より古い event は覚えない。
/// same_rows の無い event（古いサーバー）は、版だけを今の並びとする。
fn Shape::after_event(
  self : Shape,
  version : Int32,
  same_rows : Array[Int32]?,
) -> Shape {
  if version < self.layout {
    return self
  }
  { layout: version, same_rows: same_rows.unwrap_or([version]), }
}

///|
/// 歩の並びの版 base が、今の並びと同じか（same_rows にあるか、layout より後）。サーバーの stale_base と同じ決まり。
fn Shape::fits(self : Shape, base : Int32) -> Bool {
  base >= self.layout || self.same_rows.contains(base)
}
