///|
test "Writes: sent、replied、ask は待つ数と押した順の列を持つ" {
  let busy = (n : Int32, q : Array[Revert]) => Writes::Busy(waiting=n, queued=q)
  // (名前, 今, 送った後)
  let sent : Array[(String, Writes, Writes)] = [
    ("待っていない", Idle, busy(1, [])),
    ("待っている", busy(2, [Undo]), busy(3, [Undo])),
  ]
  for c in sent {
    assert_eq(c.1.sent(), c.2, msg=c.0)
  }
  // (名前, 今, 押した, 次, 今流す)
  let ask : Array[(String, Writes, Revert, Writes, Revert?)] = [
    (
      "待っていなければ元に戻すを流す",
      Idle,
      Undo,
      Idle,
      Some(Undo),
    ),
    (
      "待っていなければやり直すを流す",
      Idle,
      Redo,
      Idle,
      Some(Redo),
    ),
    ("待っていれば積む", busy(1, []), Undo, busy(1, [Undo]), None),
    ("後ろに積む", busy(1, [Undo]), Redo, busy(1, [Undo, Redo]), None),
  ]
  for c in ask {
    assert_eq(c.1.ask(c.2), (c.3, c.4), msg=c.0)
  }
  // (名前, 今, 次, 流す列)
  let replied : Array[(String, Writes, Writes, Array[Revert])] = [
    ("まだ待つ", busy(2, [Undo]), busy(1, [Undo]), []),
    ("最後の返事", busy(1, []), Idle, []),
    (
      "最後の返事は列を全部返す",
      busy(1, [Undo, Redo, Undo]),
      Idle,
      [Undo, Redo, Undo],
    ),
    ("待っていないのに来た返事は数えない", Idle, Idle, []),
  ]
  for c in replied {
    assert_eq(c.1.replied(), (c.2, c.3), msg=c.0)
  }
}

///|
/// 返事の後に待たせた列を流す筋書き。sends[i] は i 番めに流したものが書き込みを送るか（足りなければ送らない）。
/// 流した順と、終わりの状態を返す。
fn flow_after_reply(w : Writes, sends : Array[Bool]) -> (Array[Revert], Writes) {
  let ran = []
  let (w, queued) = w.replied()
  let w = w.flow(queued, (w, r) => {
    let send = sends.get(ran.length()).unwrap_or(false)
    ran.push(r)
    if send {
      w.sent()
    } else {
      w
    }
  })
  (ran, w)
}

///|
test "Writes::flow: 流した 1 つが送らなければすぐ次を流し、送れば残りはその返事を待つ" {
  let busy = (n : Int32, q : Array[Revert]) => Writes::Busy(waiting=n, queued=q)
  // (名前, 返事の前, 流したものが送るか, 流した順, 終わりの状態)
  let cases : Array[(String, Writes, Array[Bool], Array[Revert], Writes)] = [
    (
      "1 つめが送らなければ 2 つめがすぐ流れる",
      busy(1, [Undo, Undo]),
      [false, true],
      [Undo, Undo],
      busy(1, []),
    ),
    (
      "1 つめが送れば残りは待つ",
      busy(1, [Undo, Redo]),
      [true],
      [Undo],
      busy(1, [Redo]),
    ),
    (
      "どれも送らなければ全部流れる",
      busy(1, [Undo, Redo]),
      [],
      [Undo, Redo],
      Idle,
    ),
  ]
  for c in cases {
    assert_eq(flow_after_reply(c.1, c.2), (c.3, c.4), msg=c.0)
  }
  // 流した 1 つの返事を待つ間に押した分は、残りの後ろに付き、その返事で続けて流れる
  let (_, w) = flow_after_reply(busy(1, [Undo, Redo]), [true])
  let (w, now) = w.ask(Undo)
  assert_eq((w, now), (busy(1, [Redo, Undo]), None))
  assert_eq(flow_after_reply(w, []), ([Redo, Undo], Idle))
}

///|
test "Writes: 押した元に戻すとやり直すは、押した順にちょうど 1 回ずつ流れ、待つ書き込みが無ければ列は空" {
  let rng = @random.Rand::chacha8(seed=b"xcel-writes-queue-seed-32-bytes!")
  for round in 0..<300 {
    let mut w = Writes::Idle
    let asked : Array[Revert] = []
    let ran : Array[Revert] = []
    let run = (w : Writes, r : Revert) => {
      ran.push(r)
      if rng.uint(limit=2) == 0 {
        w.sent()
      } else {
        w
      }
    }
    for _ in 0..<40 {
      match rng.uint(limit=4) {
        0 => w = w.sent()
        1 => {
          let (next, queued) = w.replied()
          w = next.flow(queued, run)
        }
        k => {
          let r = if k == 2 { Revert::Undo } else { Redo }
          asked.push(r)
          let (next, now) = w.ask(r)
          w = next
          if now is Some(r) {
            w = run(w, r)
          }
        }
      }
      let msg = "round \{round}"
      assert_eq(ran, asked[:ran.length()].to_owned(), msg~)
      match w {
        Idle => assert_eq(ran.length(), asked.length(), msg~)
        // 待つ数が 0 のまま列を持つ状態を作らない（そこで積まれた分は、次の書き込みの返事まで流れない）
        Busy(waiting~, ..) => assert_true(waiting >= 1, msg~)
      }
    }
  }
}

///|
test "Shape: 古い event は覚えず、same_rows の無い event は版だけを今の並びにする" {
  let s : Shape = { layout: 5, same_rows: [5, 2], }
  // (名前, 版, same_rows, 次)
  let cases : Array[(String, Int32, Array[Int32]?, Shape)] = [
    ("後の event", 7, Some([7, 5]), { layout: 7, same_rows: [7, 5], }),
    ("同じ版の event", 5, Some([5]), { layout: 5, same_rows: [5], }),
    ("古い event は覚えない", 4, Some([4]), s),
    ("same_rows の無い event", 8, None, { layout: 8, same_rows: [8], }),
  ]
  for c in cases {
    assert_eq(s.after_event(c.1, c.2), c.3, msg=c.0)
  }
  // (名前, 歩の並びの版, 今と同じ並びか)
  let fits : Array[(String, Int32, Bool)] = [
    ("same_rows にある前の版", 2, true),
    ("same_rows に無い前の版", 3, false),
    ("今の版", 5, true),
    ("後の版", 6, true),
  ]
  for c in fits {
    assert_eq(s.fits(c.1), c.2, msg=c.0)
  }
}
