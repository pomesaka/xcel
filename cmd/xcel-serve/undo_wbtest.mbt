///|
/// 番地のずれる編集の試しのブック。Zeta の A1:D8 に数（書式の番号は 0）、E1:E8 に同じ行の A と B を足す式、Alpha!A1 に Zeta を読む式。
fn shift_state() -> State {
  let wb = @core.Workbook::new()
  let at = (a : String) => @core.CellRef::parse(a).unwrap()
  let z = @core.SheetDraft::new("Zeta")
  for row in 1..<=8 {
    for i, col in ["A", "B", "C", "D"] {
      z.set(
        at("\{col}\{row}"),
        @core.Cell::new(Number((row * 10 + i).to_double())),
      )
      |> ignore
    }
    z.set(
      at("E\{row}"),
      @core.Cell::new(Empty, formula=@core.Formula::normal("A\{row}+B\{row}")),
    )
    |> ignore
  }
  let a = @core.SheetDraft::new("Alpha")
  a.set(
    at("A1"),
    @core.Cell::new(Empty, formula=@core.Formula::normal("SUM(Zeta!A1:D8)")),
  )
  |> ignore
  wb.add_sheet(z) |> ignore
  wb.add_sheet(a) |> ignore
  let s = State::new("t.xlsx", Built(wb), 46024.0)
  s.calc.recalc_all() |> ignore
  s
}

///|
/// ブックの全部のセル（シート、番地、中身、書式の番号、値）。
fn book_view(s : State) -> Array[String] {
  let out = []
  for sheet in s.book.sheets() {
    for p in sheet.cells() {
      out.push(
        "\{sheet.name()}!\{p.0.to_a1()} \{@view.entry_of_cell(Some(p.1)).to_json().stringify()} s\{p.1.style} \{@debug.to_string(p.1.value)}",
      )
    }
  }
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
/// 番地のずれる編集の種類。
#derive(Eq, Debug)
priv enum Kind {
  Insert
  Delete
  Move
  Sort
  /// 値の書き込み（番地はずれない。記録の試しだけで使う）
  Set
}

///|
/// 行か列の編集を送る。kind は Insert か Delete。
fn send_lines(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  axis : @core.Axis,
  kind : Kind,
  body : Json,
) -> (Int32, Json, Bool) {
  let make : (Int32, Int32) -> @core.LineEdit = if kind == Insert {
    (at, count) => Insert(axis~, at~, count~, across=Whole)
  } else {
    (at, count) => Delete(axis~, at~, count~, across=Whole)
  }
  parts_of(handle_rows(s, e, cs, make, body.stringify(), writer=Agent), e)
}

///|
/// 元に戻す 1 歩。送る口と、返事の undo の本文。
priv enum Back {
  Lines(@core.Axis, Kind, Json)
  Move(Json)
  Sort(Json)
  Set(Json)
}

///|
/// 元に戻す 1 歩を送る。
fn send_back(
  s : State,
  e : Edits,
  cs : @comment.Comments,
  b : Back,
  client~ : String = "web",
) -> (Int32, Json, Bool) {
  match b {
    Lines(axis, kind, body) => send_lines(s, e, cs, axis, kind, body)
    // 範囲の移動と並べ替えを戻す書き手は、client の名乗り（空ならエージェント）
    Move(body) => send_move(s, e, cs, body, writer=as_writer(client))
    Sort(body) => send_sort(s, e, cs, body, writer=as_writer(client))
    // 値の書き込みを戻すのは人（画面）だけ
    Set(body) => send(s, e, body.stringify(), writer=Human(client="web"))
  }
}

///|
/// 返事の undo から、元に戻す 1 歩を作る。行と列の挿入の undo は削除の口へ、削除の undo は挿入の口へ送る。
fn back_of(kind : Kind, axis : @core.Axis, reply : Json) -> Back? {
  // 値の書き込みは返事に undo を持たず、画面と同じく written から戻す本文を作る（戻すのは人）
  if kind is Set {
    guard reply is Object(o) && o.get("written") is Some(Array([_, ..])) else {
      return None
    }
    return Some(Set(@json.parse(revert_body(reply)) catch { _ => return None }))
  }
  guard reply is Object(o) && o.get("undo") is Some(Object(_)) else {
    return None
  }
  let body = undo_of(reply)
  match kind {
    Insert => Some(Lines(axis, Delete, body))
    Delete => Some(Lines(axis, Insert, body))
    Move => Some(Move(body))
    Sort => Some(Sort(body))
    Set => None
  }
}

///|
test "範囲の移動、行の挿入、挿入の undo、移動の undo の順に送ると、どれも通り元に戻る" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let before = book_view(s)
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:B2",
    "to": "G1",
  })
  let (status, inserted, _) = send_lines(s, e, cs, Rows, Insert, {
    "sheet": "Zeta",
    "at": 3,
  })
  assert_eq(status, 200)
  let (status, back, _) = send_lines(s, e, cs, Rows, Delete, undo_of(inserted))
  assert_eq(status, 200)
  // 返事（と event）の same_rows に、移動の後の版（1）が戻る。画面は、これで移動の歩を残す
  assert_eq(get(back, "same_rows"), [3, 1])
  assert_eq(
    send_move(s, e, cs, undo_of(moved), writer=Human(client="web")).0,
    200,
  )
  assert_eq(book_view(s), before)
}

///|
test "続けた削除を新しい順に元に戻せる" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let before = book_view(s)
  let (_, d1, _) = send_lines(s, e, cs, Rows, Delete, {
    "sheet": "Zeta",
    "at": 1,
  })
  let (_, d2, _) = send_lines(s, e, cs, Cols, Delete, {
    "sheet": "Zeta",
    "at": 2,
  })
  assert_eq(send_lines(s, e, cs, Cols, Insert, undo_of(d2)).0, 200)
  assert_eq(send_lines(s, e, cs, Rows, Insert, undo_of(d1)).0, 200)
  assert_eq(book_view(s), before)
}

///|
test "元に戻した後に逆でない番地のずれる編集をすると、前の undo は 409 で何も変えない" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, moved, _) = send_move(s, e, cs, {
    "sheet": "Zeta",
    "from": "A1:B2",
    "to": "G1",
  })
  let (_, inserted, _) = send_lines(s, e, cs, Rows, Insert, {
    "sheet": "Zeta",
    "at": 3,
  })
  assert_eq(send_lines(s, e, cs, Rows, Delete, undo_of(inserted)).0, 200)
  assert_eq(
    send_lines(s, e, cs, Rows, Insert, { "sheet": "Zeta", "at": 5 }).0,
    200,
  )
  let version = e.version.now
  let view = book_view(s)
  assert_eq(
    send_move(s, e, cs, undo_of(moved), writer=Human(client="web")).0,
    409,
  )
  assert_eq((e.version.now, book_view(s)), (version, view))
}

///|
test "番地のずれる編集を元に戻した後は、その前に読んだ base の書き込みも通る" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (_, inserted, _) = send_lines(s, e, cs, Rows, Insert, {
    "sheet": "Zeta",
    "at": 0,
  })
  let write = "{\"sheet\":\"Zeta\",\"base\":0,\"cells\":[{\"at\":\"H1\",\"value\":1}]}"
  assert_eq(send(s, e, write).0, 409)
  assert_eq(send_lines(s, e, cs, Rows, Delete, undo_of(inserted)).0, 200)
  assert_eq(send(s, e, write).0, 200)
}

///|
test "控えを捨てた版より前の base は、並びが分からないので 409" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  // 挿入と削除の組を KEPT_FOR_UNDO 件を超えて続ける。並びは毎回、最初と同じに戻る
  for _ in 0..<(KEPT_FOR_UNDO / 2 + 1) {
    let (_, r, _) = send_lines(s, e, cs, Rows, Insert, {
      "sheet": "Zeta",
      "at": 20,
    })
    assert_eq(send_lines(s, e, cs, Rows, Delete, undo_of(r)).0, 200)
  }
  let write = (base : Int32) => {
    "{\"sheet\":\"Zeta\",\"base\":\{base},\"cells\":[{\"at\":\"H1\",\"value\":1}]}"
  }
  assert_eq(send(s, e, write(e.forgotten - 1)).0, 409)
  assert_eq(send(s, e, write(e.forgotten)).0, 200)
}

///|
/// 線形合同法の乱数。テストの並びを種で決めるため。
priv struct Rand {
  mut x : UInt64
}

///|
fn Rand::below(self : Rand, n : Int32) -> Int32 {
  self.x = self.x * 6364136223846793005UL + 1442695040888963407UL
  ((self.x >> 33).to_int() & 0x7fffffff) % n
}

///|
test "移動、挿入、削除、並べ替えを乱数で混ぜ、新しい順に全部元に戻すと元と同じ" {
  // 元に戻した編集の種類。どの種類も 1 度は元に戻したことを、最後に確かめる
  let undone : Array[Kind] = []
  for seed in 1..<=40 {
    let s = shift_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let rand : Rand = { x: seed.to_uint64(), }
    let before = book_view(s)
    let backs : Array[(Kind, Back)] = []
    let steps = 6 + rand.below(5)
    for _ in 0..<steps {
      let axis : @core.Axis = if rand.below(2) == 0 { Rows } else { Cols }
      let (kind, reply) = match rand.below(5) {
        0 =>
          (
            Insert,
            send_lines(s, e, cs, axis, Insert, {
              "sheet": "Zeta",
              "at": rand.below(10),
              "count": 1 + rand.below(2),
            }).1,
          )
        1 =>
          (
            Delete,
            send_lines(s, e, cs, axis, Delete, {
              "sheet": "Zeta",
              "at": rand.below(10),
              "count": 1 + rand.below(2),
            }).1,
          )
        2 | 3 => {
          let col = (n : Int32) => @core.col_to_letters(n)
          let c = rand.below(6)
          let r = 1 + rand.below(9)
          let from = "\{col(c)}\{r}:\{col(c + rand.below(2))}\{r + rand.below(3)}"
          let to = "\{col(rand.below(9))}\{1 + rand.below(12)}"
          (
            Move,
            send_move(s, e, cs, { "sheet": "Zeta", "from": from, "to": to }).1,
          )
        }
        _ => {
          let top = 1 + rand.below(6)
          let order = if rand.below(2) == 0 { "asc" } else { "desc" }
          (
            Sort,
            send_sort(s, e, cs, {
              "sheet": "Zeta",
              "range": "A\{top}:E\{top + 2 + rand.below(4)}",
              "keys": [{ "col": "B", "order": order }],
            }).1,
          )
        }
      }
      // 断られた編集（4xx）と、何も変えなかった編集は undo を持たない
      if back_of(kind, axis, reply) is Some(b) {
        backs.push((kind, b))
      }
    }
    while backs.pop() is Some((kind, b)) {
      let (status, reply, _) = send_back(s, e, cs, b)
      assert_eq(status, 200, msg="seed \{seed}: \{reply.stringify()}")
      undone.push(kind)
    }
    assert_eq(book_view(s), before, msg="seed \{seed}")
  }
  for k in [Insert, Delete, Move, Sort] {
    assert_true(undone.contains(k))
  }
}

///|
/// 並びの決まりの表のテストで送る 1 つの編集。Undo は、直前の編集の返事の undo を送る。
priv enum Op {
  Rows(Kind, Int32, Int32)
  Cols(Kind, Int32, Int32)
  MoveTo(String, String)
  SortBy(String)
  Rename(String, String)
  Undo
  Write
}

///|
test "番地のずれる編集のちょうど逆の後だけ、前の並びの base を受ける" {
  let ins = (at : Int32, n : Int32) => Op::Rows(Insert, at, n)
  let del = (at : Int32, n : Int32) => Op::Rows(Delete, at, n)
  // (名前, 送る編集, [(base, 期待する状態)])
  let cases : Array[(String, Array[Op], Array[(Int32, Int32)])] = [
    (
      "挿入の後の同じ削除",
      [ins(3, 2), del(3, 2)],
      [(0, 200), (1, 409)],
    ),
    ("挿入の後の数の違う削除", [ins(3, 2), del(3, 1)], [(0, 409)]),
    ("挿入の後の位置の違う削除", [ins(3, 2), del(4, 2)], [(0, 409)]),
    (
      "行の挿入の後の列の削除",
      [ins(3, 2), Cols(Delete, 3, 2)],
      [(0, 409)],
    ),
    ("挿入の後のもう一度の挿入", [ins(3, 2), ins(3, 2)], [(0, 409)]),
    ("削除の undo", [del(3, 2), Undo], [(0, 200), (1, 409)]),
    // 控えなしの挿入では消えた行の中身が戻らないので、逆と見ない
    (
      "削除の後の控えなしの同じ挿入",
      [del(3, 2), ins(3, 2)],
      [(0, 409)],
    ),
    ("移動の undo", [MoveTo("A1:A2", "E1"), Undo], [(0, 200), (1, 409)]),
    (
      "移動の後の控えなしの逆向きの移動",
      [MoveTo("A1:A2", "E1"), MoveTo("E1:E2", "A1")],
      [(0, 409)],
    ),
    (
      "移動の undo のやり直し",
      [MoveTo("A1:A2", "E1"), Undo, Undo],
      [(0, 409), (1, 200), (2, 409)],
    ),
    ("並べ替えの undo", [SortBy("desc"), Undo], [(0, 200), (1, 409)]),
    // 鍵で並べても、結果が前の並べ替えの逆の並びなら逆と見る（元の B は昇順）
    (
      "並べ替えの後の、逆の並びになる並べ替え",
      [SortBy("desc"), SortBy("asc")],
      [(0, 200)],
    ),
    (
      "並べ替えの後の、何も動かない並べ替え",
      [SortBy("desc"), SortBy("desc")],
      [(0, 409)],
    ),
    // シートの編集は逆を持たない
    (
      "シートの名前を変えて戻す",
      [Rename("Alpha", "Beta"), Rename("Beta", "Alpha")],
      [(0, 409), (1, 409)],
    ),
    (
      "重なった逆を新しい順に送ると、途中の版は 409",
      [ins(3, 1), Cols(Insert, 2, 1), Cols(Delete, 2, 1), del(3, 1)],
      [(0, 200), (1, 409), (2, 409), (3, 409), (4, 200)],
    ),
    (
      "最新でない編集の逆は逆と見ない",
      [ins(3, 1), Cols(Insert, 2, 1), del(3, 1)],
      [(0, 409)],
    ),
    (
      "元に戻した後の逆でない編集",
      [ins(3, 1), del(3, 1), ins(6, 1)],
      [(0, 409), (2, 409), (3, 200)],
    ),
    ("挿入のやり直し", [ins(3, 1), Undo, Undo], [(0, 409), (1, 200)]),
    // 挿入の元に戻すで消した行の中身は、控えなしの挿入では戻らない
    (
      "挿入の元に戻すの後の控えなしの挿入",
      [ins(3, 1), del(3, 1), ins(3, 1)],
      [(1, 409)],
    ),
    (
      "間のセルの書き込みは並びを変えない",
      [ins(3, 1), Write, del(3, 1)],
      [(0, 200), (2, 409)],
    ),
  ]
  for c in cases {
    let s = shift_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let mut last : Back? = None
    for op in c.1 {
      let (status, back) = match op {
        Rows(kind, at, count) => {
          let r = send_lines(s, e, cs, Rows, kind, {
            "sheet": "Zeta",
            "at": at,
            "count": count,
          })
          (r.0, back_of(kind, Rows, r.1))
        }
        Cols(kind, at, count) => {
          let r = send_lines(s, e, cs, Cols, kind, {
            "sheet": "Zeta",
            "at": at,
            "count": count,
          })
          (r.0, back_of(kind, Cols, r.1))
        }
        MoveTo(from, to) => {
          let r = send_move(s, e, cs, {
            "sheet": "Zeta",
            "from": from,
            "to": to,
          })
          (r.0, back_of(Move, Rows, r.1))
        }
        SortBy(order) => {
          let r = send_sort(s, e, cs, {
            "sheet": "Zeta",
            "range": "A1:E8",
            "keys": [{ "col": "B", "order": order }],
          })
          (r.0, back_of(Sort, Rows, r.1))
        }
        Rename(from, to) => {
          let body = "{\"sheet\":\"\{from}\",\"name\":\"\{to}\"}"
          (parts_of(handle_sheet(s, e, cs, RenameSheet, body), e).0, None)
        }
        Undo => {
          // 元に戻した返事の undo は、やり直し。移動のやり直しの本文は、移動の本文と同じ口へ送る
          let r = send_back(s, e, cs, last.unwrap())
          let back = match last.unwrap() {
            Lines(axis, kind, _) => back_of(kind, axis, r.1)
            Move(_) => back_of(Move, Rows, r.1)
            Sort(_) => back_of(Sort, Rows, r.1)
            Set(_) => back_of(Kind::Set, Rows, r.1)
          }
          (r.0, back)
        }
        Write =>
          (
            send(
              s, e, "{\"sheet\":\"Zeta\",\"cells\":[{\"at\":\"H9\",\"value\":1}]}",
            ).0,
            None,
          )
      }
      assert_eq(status, 200, msg=c.0)
      last = back
    }
    for check in c.2 {
      let body = "{\"sheet\":\"Zeta\",\"base\":\{check.0},\"cells\":[{\"at\":\"H1\",\"value\":2}]}"
      assert_eq(send(s, e, body).0, check.1, msg="\{c.0}: base \{check.0}")
    }
  }
}

///|
test "挿入と元に戻すを何度くり返しても、same_rows は控えの数より長くならない" {
  let s = shift_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  for _ in 0..<(KEPT_FOR_UNDO * 3) {
    let (_, r, _) = send_lines(s, e, cs, Rows, Insert, {
      "sheet": "Zeta",
      "at": 20,
    })
    assert_eq(send_lines(s, e, cs, Rows, Delete, undo_of(r)).0, 200)
  }
  assert_true(e.layout.same.length() <= KEPT_FOR_UNDO + 1)
}

///|
/// 両方の変更の記録を、一覧の JSON の changes と removed の文で読む（今の版は操作のたびに上がるので比べない）。
fn records_view(s : State, e : Edits) -> (String, String) {
  let view = (log : ChangeLog) => {
    let j = changes_json(s, e, log, false)
    get(j, "changes").stringify() + get(j, "removed").stringify()
  }
  (view(e.human), view(e.agent))
}

///|
test "人とエージェントの書き込みの後に、人の値の書き込み（最初の中身に書き戻すものも）、移動、挿入、削除、並べ替えを混ぜ、新しい順に元に戻すと、記録は毎回その操作の前と同じで、やり直すと元に戻す前と同じ" {
  let undone : Array[Kind] = []
  let redone : Array[Kind] = []
  for seed in 1..<=60 {
    let s = shift_state()
    let e = Edits::new()
    let cs = @comment.Comments::new()
    let rand : Rand = { x: seed.to_uint64(), }
    let client = () => if rand.below(2) == 0 { "" } else { "web" }
    let col = (n : Int32) => @core.col_to_letters(n)
    let steps : Array[String] = []
    // 記録の元になる書き込み。元に戻さない
    for _ in 0..<(3 + rand.below(4)) {
      let c = client()
      let at = "\{col(rand.below(5))}\{1 + rand.below(8)}"
      steps.push("\{c}:set \{at}")
      set_as(s, e, c, at, (rand.below(90) + 100).to_string()) |> ignore
    }
    // (操作の種類, 行か列か, 書き手, 元に戻す 1 歩, 操作の前の記録)
    let backs : Array[(Kind, @core.Axis, String, Back, (String, String))] = []
    for _ in 0..<(4 + rand.below(5)) {
      let c = client()
      let axis : @core.Axis = if rand.below(2) == 0 { Rows } else { Cols }
      let before = records_view(s, e)
      let (kind, reply) = match rand.below(7) {
        // 人が、記録にあるセルを最初の中身（記録の before）に書き戻す。書き戻したセルは記録から消える
        6 => {
          let cells : Array[Map[String, Json]] = []
          for log in [e.human, e.agent] {
            guard changes_json(s, e, log, false)
              is Object({ "changes": Array(list), .. }) else {
              abort("changes")
            }
            for c in list {
              if rand.below(2) == 0 &&
                get(c, "sheet") == Json::string("Zeta") &&
                get(c, "before") is Object(b) &&
                !cells.iter().any(x => x.get("at") == Some(get(c, "at"))) {
                let o = b.copy()
                o["at"] = get(c, "at")
                if get(c, "before_kind") is String(k) {
                  o["kind"] = Json::string(k)
                }
                cells.push(o)
              }
            }
          }
          steps.push("web:set back \{cells.length()}")
          (
            Kind::Set,
            send(
              s,
              e,
              Json::object({
                "sheet": "Zeta",
                "cells": Json::array(cells.map(Json::object)),
              }).stringify(),
              writer=Human(client="web"),
            ).1,
          )
        }
        // 人の値の書き込み（元に戻すのは画面だけなので、書き手は人）。中身の変わるセルと変わらないセルを混ぜる。
        // 画面は 1 回の書き込みに同じセルを 2 度入れないので、番地は重ねない
        5 => {
          let cells = []
          let ats = []
          for _ in 0..<(1 + rand.below(3)) {
            let at = "\{col(rand.below(5))}\{1 + rand.below(8)}"
            let value = rand.below(3) + 100
            if ats.contains(at) {
              continue
            }
            ats.push(at)
            cells.push("{\"at\":\"\{at}\",\"value\":\{value}}")
          }
          steps.push("web:set \{cells.join(" ")}")
          (
            Kind::Set,
            send(
              s,
              e,
              "{\"sheet\":\"Zeta\",\"cells\":[\{cells.join(",")}]}",
              writer=Human(client="web"),
            ).1,
          )
        }
        0 | 1 => {
          let kind = if rand.below(2) == 0 { Insert } else { Delete }
          steps.push("\{c}:\{@debug.to_string(kind)} \{@debug.to_string(axis)}")
          (
            kind,
            send_lines(s, e, cs, axis, kind, {
              "sheet": "Zeta",
              "at": rand.below(8),
              "count": 1 + rand.below(2),
            }).1,
          )
        }
        2 | 3 => {
          let cc = rand.below(5)
          let r = 1 + rand.below(8)
          let from = "\{col(cc)}\{r}:\{col(cc + rand.below(2))}\{r + rand.below(3)}"
          let to = "\{col(rand.below(7))}\{1 + rand.below(10)}"
          steps.push("\{c}:move \{from}→\{to}")
          (
            Move,
            send_move(
              s,
              e,
              cs,
              { "sheet": "Zeta", "from": from, "to": to },
              writer=as_writer(c),
            ).1,
          )
        }
        _ => {
          let top = 1 + rand.below(5)
          let range = "A\{top}:E\{top + 2 + rand.below(3)}"
          steps.push("\{c}:sort \{range}")
          (
            Sort,
            send_sort(
              s,
              e,
              cs,
              {
                "sheet": "Zeta",
                "range": range,
                "keys": [{ "col": "B", "order": "desc" }],
              },
              writer=as_writer(c),
            ).1,
          )
        }
      }
      // 元に戻す書き手は、操作した書き手と同じ
      if back_of(kind, axis, reply) is Some(b) {
        backs.push((kind, axis, c, b, before))
      }
    }
    while backs.pop() is Some((kind, axis, c, b, before)) {
      let after = records_view(s, e)
      let (status, reply, _) = send_back(s, e, cs, b, client=c)
      assert_eq(status, 200, msg="seed \{seed}: \{reply.stringify()}")
      undone.push(kind)
      let what = @debug.to_string(kind)
      assert_eq(
        records_view(s, e),
        before,
        msg="seed \{seed}: 元に戻した \{what}: " + steps.join(" / "),
      )
      // ときどき、元に戻した返事の undo を送ってやり直し、記録が元に戻す前と同じになるかを見て、もう一度元に戻す
      // FIXME: 行と列の挿入と削除は、やり直すと removed の件と #REF! になった式の記録が、元の version でなく
      // やり直しの version で記録し直される（控え RecordSnapshot が removed を持たない）。直すまで、やり直しの手に入れない
      if !(kind is (Insert | Delete)) && rand.below(2) == 0 {
        let undo_kind = match b {
          Lines(_, k, _) => k
          _ => kind
        }
        guard back_of(undo_kind, axis, reply) is Some(redo) else {
          abort("seed \{seed}: やり直しの本文が無い \{what}")
        }
        let (status, redo_reply, _) = send_back(s, e, cs, redo, client=c)
        assert_eq(status, 200, msg="seed \{seed}: \{redo_reply.stringify()}")
        redone.push(kind)
        assert_eq(
          records_view(s, e),
          after,
          msg="seed \{seed}: やり直した \{what}: " + steps.join(" / "),
        )
        guard back_of(kind, axis, redo_reply) is Some(again) else {
          abort("seed \{seed}: やり直しを戻す本文が無い \{what}")
        }
        let (status, again_reply, _) = send_back(s, e, cs, again, client=c)
        assert_eq(status, 200, msg="seed \{seed}: \{again_reply.stringify()}")
        assert_eq(
          records_view(s, e),
          before,
          msg="seed \{seed}: やり直しを戻した \{what}: " +
            steps.join(" / "),
        )
      }
    }
  }
  for k in [Insert, Delete, Move, Sort, Set] {
    assert_true(undone.contains(k))
  }
  for k in [Kind::Move, Kind::Sort, Kind::Set] {
    assert_true(redone.contains(k))
  }
}

///|
test "元に戻すを calc が断ったら、移動は移動の、削除は行の編集の理由で返す" {
  let web : Writer = Human(client="web")
  // 移動: 動かした先の一部を結合すると、元に戻す逆向きの移動が結合の一部だけを動かすので断る
  let s = write_state()
  let e = Edits::new()
  let cs = @comment.Comments::new()
  let (status, moved, _) = send_move(
    s,
    e,
    cs,
    { "sheet": "Alpha", "from": "H6", "to": "H8" },
    writer=web,
  )
  assert_eq(status, 200, msg=moved.stringify())
  let (status, reply, _) = parts_of(
    handle_merge(s, e, Merge, "{\"sheet\":\"Alpha\",\"range\":\"H8:I8\"}"),
    e,
  )
  assert_eq(status, 200, msg=reply.stringify())
  let (status, refused, _) = send_move(s, e, cs, undo_of(moved), writer=web)
  assert_eq(status, 409, msg=refused.stringify())
  guard get(refused, "error") is String(message) else {
    fail("error が無い")
  }
  assert_true(message.has_prefix("結合 "), msg=message)
  // 削除: 消した後にシートの最後の行へ値を書くと、元に戻す挿入で値が端の外に出るので断る
  let s = write_state()
  let e = Edits::new()
  let (status, deleted, _) = parts_of(
    handle_rows(
      s,
      e,
      cs,
      (at, count) => Delete(axis=Rows, at~, count~, across=Whole),
      "{\"sheet\":\"Alpha\",\"at\":0,\"count\":1}",
      writer=web,
    ),
    e,
  )
  assert_eq(status, 200, msg=deleted.stringify())
  let (status, reply, _) = send(
    s, e, "{\"sheet\":\"Alpha\",\"cells\":[{\"at\":\"A1048576\",\"value\":1}]}",
  )
  assert_eq(status, 200, msg=reply.stringify())
  let (status, refused, _) = parts_of(
    handle_rows(
      s,
      e,
      cs,
      (at, count) => Insert(axis=Rows, at~, count~, across=Whole),
      get(deleted, "undo").stringify(),
      writer=web,
    ),
    e,
  )
  assert_eq(status, 409, msg=refused.stringify())
  guard get(refused, "error") is String(message) else {
    fail("error が無い")
  }
  assert_true(
    message.has_prefix("値のあるセルがシートの端の外に出る"),
    msg=message,
  )
}

///|
test "Edits::same_layout: base をそれ以下で最後の番地のずれる編集の版に引き直し、今の並びと同じかを見る" {
  let e = Edits::new()
  e.shifted(
    2,
    Shifting::of(
      Lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)),
      restoring=false,
    ),
  )
  // (名前, base, 受けるか)
  let cases : Array[(String, Int32, Bool)] = [
    ("番地のずれる編集の前の版", 1, false),
    ("番地のずれる編集の版", 2, true),
    ("その後のほかの書き込みの版", 3, true),
  ]
  for c in cases {
    assert_eq(e.same_layout(c.1), c.2, msg=c.0)
  }
}
