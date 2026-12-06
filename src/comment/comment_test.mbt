///|
fn range(a1 : String) -> @core.Range {
  @core.Range::parse(a1).unwrap()
}

///|
/// 人の文、Claude の返事、解決済みを持つコメントの組。
fn sample() -> @comment.Comments raise {
  let cs = @comment.Comments::new()
  let _ = cs.add(
    sheet="タスク",
    range=range("B3:C5"),
    text="これは何？",
    at="t1",
  )
  let _ = cs.say("c1", by=Claude, text="担当の列です", at="t2")
  let _ = cs.add(
    sheet="一覧",
    range=range("A1"),
    text="確かめて",
    at="t3",
  )
  let _ = cs.set_unsent("c2", true)
  let _ = cs.add(sheet="タスク", range=range("D4"), text="済み", at="t4")
  let _ = cs.set_resolved("c3", true)
  cs
}

///|
test "ファイルの形に書いて読み直すと同じ" {
  let cs = sample()
  // ディスクの番地（place）はファイルの中の持ち方なので、外に見える形で比べる
  assert_eq(
    @comment.Comments::parse(cs.to_json().stringify()).to_json(),
    cs.to_json(),
  )
}

///|
test "add: id は今ある最大の数の次で、数で比べる" {
  let cs = @comment.Comments::parse(
    (
      {
        "version": 1,
        "comments": [
          {
            "id": "c2",
            "sheet": "S",
            "range": "A1",
            "thread": [{ "by": "human", "at": "t", "text": "x" }],
          },
          {
            "id": "c10",
            "sheet": "S",
            "range": "A1:A1",
            "thread": [{ "by": "human", "at": "t", "text": "x" }],
          },
        ],
      } : Json).stringify(),
  )
  let c = cs.add(sheet="S", range=range("A2"), text="y", at="t")
  assert_eq(c.id, "c11")
  // A1:A1 は A1 にそろえて書き出す
  assert_eq(
    cs.get("c10").unwrap().to_json().stringify().contains("\"range\":\"A1\""),
    true,
  )
}

///|
test "形の違うファイルは読み込みで断る" {
  let one = (c : Json) => ({ "version": 1, "comments": [c] } : Json).stringify()
  let ok_thread : Json = [{ "by": "human", "at": "t", "text": "x" }]
  let cases : Array[(String, String)] = [
    ("JSON でない", "{"),
    ("version が 1 でない", "{\"version\": 2, \"comments\": []}"),
    ("comments が無い", "{\"version\": 1}"),
    (
      "id の重なり",
      (
        {
          "version": 1,
          "comments": [
            { "id": "c1", "sheet": "S", "range": "A1", "thread": ok_thread },
            { "id": "c1", "sheet": "S", "range": "B1", "thread": ok_thread },
          ],
        } : Json).stringify(),
    ),
    (
      "範囲が読めない",
      one({ "id": "c1", "sheet": "S", "range": "A1:", "thread": ok_thread }),
    ),
    (
      "thread が空",
      one({ "id": "c1", "sheet": "S", "range": "A1", "thread": [] }),
    ),
    (
      "by が違う",
      one({
        "id": "c1",
        "sheet": "S",
        "range": "A1",
        "thread": [{ "by": "bot", "at": "t", "text": "x" }],
      }),
    ),
    (
      "最初が Claude の文",
      one({
        "id": "c1",
        "sheet": "S",
        "range": "A1",
        "thread": [{ "by": "claude", "at": "t", "text": "x" }],
      }),
    ),
    (
      "シートが空",
      one({ "id": "c1", "sheet": "", "range": "A1", "thread": ok_thread }),
    ),
  ]
  for c in cases {
    let got = try {
      let _ = @comment.Comments::parse(c.1)
      "accepted"
    } catch {
      @comment.CommentError(_) => "rejected"
    }
    assert_eq((c.0, got), (c.0, "rejected"))
  }
}

///|
test "waiting: 最後が人の文で、届いていて、未解決のときだけ" {
  let cs = sample()
  let _ = cs.add(sheet="S", range=range("A1"), text="待ち", at="t")
  let cases : Array[(String, String, Bool)] = [
    ("c1", "最後が Claude の返事", false),
    ("c2", "届け先が無かった", false),
    ("c3", "解決済み", false),
    ("c4", "届いて返事待ち", true),
  ]
  for c in cases {
    assert_eq((c.1, cs.get(c.0).unwrap().waiting()), (c.1, c.2))
  }
}

///|
test "空白だけの本文と、無いコメントへの書き込みは断る" {
  let cs = sample()
  let attempts : Array[(String, () -> Unit raise)] = [
    (
      "add の空白",
      () => ignore(cs.add(sheet="S", range=range("A1"), text="  \n", at="t")),
    ),
    ("say の空", () => ignore(cs.say("c1", by=Human, text="", at="t"))),
    ("無い id", () => ignore(cs.say("c9", by=Claude, text="x", at="t"))),
    ("無い id の解決", () => ignore(cs.set_resolved("c9", true))),
  ]
  for a in attempts {
    let got = try {
      (a.1)()
      "accepted"
    } catch {
      _ => "rejected"
    }
    assert_eq((a.0, got), (a.0, "rejected"))
  }
  assert_eq(cs.items.length(), 3)
}

///|
test "say: Claude の返事は unsent を外し、人の文は解決済みを戻す" {
  let cs = sample()
  assert_eq(cs.say("c2", by=Claude, text="見ました", at="t").unsent, false)
  assert_eq(cs.say("c3", by=Human, text="まだ", at="t").resolved, false)
}

///|
test "payload: text は最後の人の文、thread はそれより前" {
  let cs = sample()
  let _ = cs.say("c1", by=Human, text="ありがとう、次は？", at="t3")
  let _ = cs.say("c1", by=Claude, text="次はこれ", at="t4")
  let p = cs
    .get("c1")
    .unwrap()
    .payload(book="/w/b.xlsx", at="now", cells=[], cells_truncated=false)
  assert_eq(p, {
    "at": "now",
    "kind": "comment",
    "id": "c1",
    "book": "/w/b.xlsx",
    "sheet": "タスク",
    "range": "B3:C5",
    "text": "ありがとう、次は？",
    "thread": [
      { "by": "human", "at": "t1", "text": "これは何？" },
      { "by": "claude", "at": "t2", "text": "担当の列です" },
    ],
    "resolved": false,
    "cells": [],
    "cells_truncated": false,
  })
}

///|
test "edit_lines: 編集したシートのコメントの範囲だけをずらし、全部消えたものは消す" {
  // sample は c1 タスク!B3:C5、c2 一覧!A1、c3 タスク!D4
  // (シート, 編集, 残る (id, 範囲), 消える id)
  let cases : Array[
    (String, @core.LineEdit, Array[(String, String)], Array[String]),
  ] = [
    (
      "タスク",
      Insert(axis=Rows, at=0, count=2, across=Whole),
      [("c1", "B5:C7"), ("c2", "A1"), ("c3", "D6")],
      [],
    ),
    (
      "タスク",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      [("c1", "B3:C4"), ("c2", "A1")],
      ["c3"],
    ),
    (
      "一覧",
      Delete(axis=Rows, at=0, count=1, across=Whole),
      [("c1", "B3:C5"), ("c3", "D4")],
      ["c2"],
    ),
    (
      "一覧",
      Insert(axis=Rows, at=5, count=1, across=Whole),
      [("c1", "B3:C5"), ("c2", "A1"), ("c3", "D4")],
      [],
    ),
  ]
  for i, c in cases {
    let cs = sample()
    let removed = cs.edit_lines(c.0, c.1)
    assert_eq(removed, c.3, msg="case \{i}")
    let ids = ["c1", "c2", "c3"]
    let left = ids.filter_map(id => cs.get(id).map(x => (id, x.range.to_a1())))
    assert_eq(left, c.2, msg="case \{i}")
  }
}

///|
test "sort_rows: 1 行の中で列が範囲の中のコメントだけを、行と一緒に動かす" {
  let cs = @comment.Comments::new()
  // (シート, 範囲)
  let items : Array[(String, String)] = [
    ("S", "B2"),
    ("S", "A3:C3"),
    ("S", "B2:B3"),
    ("S", "C4:D4"),
    ("T", "B2"),
    ("S", "A4"),
  ]
  for it in items {
    let _ = cs.add(sheet=it.0, range=range(it.1), text="x", at="t1")
  }
  // S!A2:C4 を 4、2、3 行目の順に（0 から数えた行で 3、1、2）
  let order : @core.RowOrder = {
    sheet: "s",
    range: range("A2:C4"),
    rows: [3, 1, 2],
  }
  let moved = cs.sort_rows(order)
  assert_eq(moved, ["c1", "c2", "c6"])
  let ids = ["c1", "c2", "c3", "c4", "c5", "c6"]
  assert_eq(ids.map(id => cs.get(id).unwrap().range.to_a1()), [
    "B3", "A4:C4", "B2:B3", "C4:D4", "B2", "A2",
  ])
}

///|
test "edit_lines: シートの名前は大文字小文字を区別しない" {
  let cs = @comment.Comments::new()
  let _ = cs.add(sheet="Sheet1", range=range("A2"), text="x", at="t1")
  let _ = cs.edit_lines(
    "SHEET1",
    Insert(axis=Rows, at=0, count=1, across=Whole),
  )
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A3"))
}

///|
test "to_file_json: 保存していない行の編集を逆に当てた番地で書き、足した行だけのコメントに snapped を立てる" {
  let cs = sample()
  // sample は c1 タスク!B3:C5、c2 一覧!A1、c3 タスク!D4。保存していない編集は、タスクの 1 行目の前に 1 行と、一覧の 2 行目を消す
  let _ = cs.add(
    sheet="タスク",
    range=range("A1"),
    text="足した行",
    at="t5",
  )
  let unsaved : Array[@comment.BookEdit] = [
    Lines("タスク", Insert(axis=Rows, at=0, count=1, across=Whole)),
    Lines("一覧", Delete(axis=Rows, at=1, count=1, across=Whole)),
  ]
  let back = @comment.Comments::parse(cs.to_file_json(unsaved[:]).stringify())
  let got = ["c1", "c2", "c3", "c4"].map(id => {
    let c = back.get(id).unwrap()
    (id, c.range.to_a1(), c.snapped)
  })
  assert_eq(got, [
    ("c1", "B2:C4", false),
    ("c2", "A1", false),
    ("c3", "D3", false),
    ("c4", "A1", true),
  ])
  // 保存していない編集が無ければ、今の番地のまま
  assert_eq(
    @comment.Comments::parse(cs.to_file_json([][:]).stringify()).to_json(),
    cs.to_json(),
  )
}

///|
test "Comment::from_json: to_json の形を読み戻す" {
  let cs = @comment.Comments::new()
  let c = cs.add(
    sheet="S",
    range=@core.Range::parse("B3:C5").unwrap(),
    at="2026-12-05T21:03:00+09:00",
    text="見て",
  )
  assert_eq(@comment.Comment::from_json(c.to_json()).to_json(), c.to_json())
}

///|
test "to_file_json: 保存していない列の編集も逆に当て、足した列だけのコメントは手前の列に寄せる" {
  let cs = sample()
  // sample は c1 タスク!B3:C5、c3 タスク!D4。保存していない編集は、タスクの B の前に 1 列。
  // c1 は足した列 B から始まるので、元の B（今の C）からの範囲に縮む
  let _ = cs.add(
    sheet="タスク",
    range=range("B1"),
    text="足した列",
    at="t5",
  )
  let unsaved : Array[@comment.BookEdit] = [
    Lines("タスク", Insert(axis=Cols, at=1, count=1, across=Whole)),
  ]
  let back = @comment.Comments::parse(cs.to_file_json(unsaved[:]).stringify())
  let got = ["c1", "c3", "c4"].map(id => {
    let c = back.get(id).unwrap()
    (id, c.range.to_a1(), c.snapped)
  })
  assert_eq(got, [
    ("c1", "B3:B5", false),
    ("c3", "C4", false),
    ("c4", "A1", true),
  ])
}

///|
test "ファイルから読んだコメントは、保存していない削除で縮んでも消えても、保存するまでファイルに元の番地で書く" {
  let file = "{\"version\":1,\"comments\":[" +
    "{\"id\":\"c1\",\"sheet\":\"S\",\"range\":\"B2:C3\",\"thread\":[{\"by\":\"human\",\"at\":\"t\",\"text\":\"x\"}]}," +
    "{\"id\":\"c2\",\"sheet\":\"S\",\"range\":\"A2\",\"thread\":[{\"by\":\"human\",\"at\":\"t\",\"text\":\"y\"}]}]}"
  let cs = @comment.Comments::parse(file)
  let del : @core.LineEdit = Delete(axis=Rows, at=1, count=1, across=Whole)
  assert_eq(cs.edit_lines("S", del), ["c2"])
  // 画面と API には今の番地で、消えたコメントは出ない
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("B2:C2"))
  assert_eq(cs.get("c2"), None)
  let ranges = (j : Json) => {
    let back = @comment.Comments::parse(j.stringify())
    back.items.map(c => (c.id, c.range.to_a1()))
  }
  // ファイルには、ディスクの xlsx の番地で書く（起動し直すと元の広さで戻る）
  let unsaved : Array[@comment.BookEdit] = [Lines("S", del)]
  assert_eq(ranges(cs.to_file_json(unsaved[:])), [("c1", "B2:C3"), ("c2", "A2")])
  // 消えたコメントの id は使い回さない
  let added = cs.add(
    sheet="S",
    range=@core.Range::parse("D1").unwrap(),
    text="z",
    at="t",
  )
  assert_eq(added.id, "c3")
  // 保存したら今の番地に揃え、消えたコメントをファイルからも除く
  cs.saved([][:])
  assert_eq(ranges(cs.to_file_json([][:])), [("c1", "B2:C2"), ("c3", "D1")])
}

///|
/// シート S の A1 にディスクのコメント（ファイルから読んだもの）を 1 つ持つ組。
fn on_disk(sheet : String) -> @comment.Comments raise {
  @comment.Comments::parse(
    "{\"version\":1,\"comments\":[{\"id\":\"c1\",\"sheet\":\"\{sheet}\",\"range\":\"A1\",\"thread\":[{\"by\":\"human\",\"at\":\"t\",\"text\":\"x\"}]}]}",
  )
}

///|
/// ファイルに書く（id, シート, 範囲）。
fn file_places(
  cs : @comment.Comments,
  unsaved : Array[@comment.BookEdit],
) -> Array[(String, String, String)] raise {
  @comment.Comments::parse(cs.to_file_json(unsaved[:]).stringify()).items.map(c => {
    (c.id, c.sheet, c.range.to_a1())
  })
}

///|
test "edit_sheet: 名前の変更でコメントの今のシートを付け替え、削除でそのシートのコメントを消す" {
  let cases : Array[(@core.SheetEdit, Array[String], Array[(String, String)])] = [
    (
      Rename(from="TASK", to="X"),
      [],
      [("c1", "X"), ("c2", "一覧"), ("c3", "X")],
    ),
    (
      Add(name="N"),
      [],
      [("c1", "タスク"), ("c2", "一覧"), ("c3", "タスク")],
    ),
    (Delete(name="一覧"), ["c2"], [("c1", "タスク"), ("c3", "タスク")]),
  ]
  for i, c in cases {
    let cs = sample()
    // sample のシートの名前を、大文字小文字の違う綴りで指せるよう Task に変えておく
    let _ = cs.edit_sheet(Rename(from="タスク", to="Task"))
    let (edit, removed, left) = c
    let edit : @core.SheetEdit = match edit {
      Add(..) | Delete(..) => edit
      Rename(to~, ..) => Rename(from="task", to~)
    }
    let left = left.map(p => {
      (p.0, if p.1 == "タスク" { "Task" } else { p.1 })
    })
    assert_eq(cs.edit_sheet(edit), removed, msg="case \{i}")
    assert_eq(cs.items.map(x => (x.id, x.sheet)), left, msg="case \{i}")
  }
}

///|
test "open_on_sheet: 未解決で画面に見えるコメントがあるときだけ true" {
  let cs = sample()
  // c1 タスク（未解決）、c2 一覧（未解決）、c3 タスク（解決済み）
  assert_true(cs.open_on_sheet("タスク"))
  let _ = cs.set_resolved("c1", true)
  assert_true(!cs.open_on_sheet("タスク"))
  assert_true(!cs.open_on_sheet("無い"))
  // 行の削除で範囲が消えて保存を待つ未解決のコメントは数えない
  let d = on_disk("S")
  assert_true(d.open_on_sheet("s"))
  let _ = d.edit_lines("S", Delete(axis=Rows, at=0, count=1, across=Whole))
  assert_true(!d.open_on_sheet("S"))
}

///|
test "to_file_json: 保存していないシートの編集を逆にたどり、ディスクのシートの名前で書く" {
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let cases : Array[(Array[@comment.BookEdit], String, (String, String))] = [
    // (保存していない編集, 編集の後に足すコメントのシート, (足したコメントのシート, 範囲))
    ([Sheet(Rename(from="S", to="T"))], "t", ("S", "A2")),
    (
      [Sheet(Rename(from="S", to="T")), Sheet(Rename(from="T", to="U"))],
      "U",
      ("S", "A2"),
    ),
    ([Lines("S", ins), Sheet(Rename(from="S", to="T"))], "T", ("S", "A1")),
    ([Sheet(Rename(from="S", to="T")), Lines("T", ins)], "T", ("S", "A1")),
    // 保存の後に足したシートは、ディスクに無いので今の名前と範囲で書く
    ([Sheet(Add(name="N")), Lines("N", ins)], "N", ("N", "A2")),
    ([Sheet(Add(name="N")), Sheet(Rename(from="N", to="M"))], "M", ("M", "A2")),
  ]
  for i, c in cases {
    let (unsaved, sheet, want) = c
    let cs = on_disk("S")
    for e in unsaved {
      match e {
        Lines(s, l) => ignore(cs.edit_lines(s, l))
        Sheet(s) => ignore(cs.edit_sheet(s))
      }
    }
    let _ = cs.add(sheet~, range=range("A2"), text="y", at="t")
    // ディスクのコメント c1 はいつも S!A1。足したコメント c2 は今の A2 から逆にたどる
    assert_eq(
      file_places(cs, unsaved),
      [("c1", "S", "A1"), ("c2", want.0, want.1)],
      msg="case \{i}",
    )
  }
}

///|
test "to_file_json: 名前を入れ替えたシートのコメントは、ディスクで入れ替える前の名前で書く" {
  let swap : Array[@comment.BookEdit] = [
    Sheet(Rename(from="A", to="Tmp")),
    Sheet(Rename(from="B", to="A")),
    Sheet(Rename(from="Tmp", to="B")),
  ]
  let cs = @comment.Comments::new()
  for e in swap {
    if e is Sheet(s) {
      ignore(cs.edit_sheet(s))
    }
  }
  let _ = cs.add(sheet="A", range=range("C3"), text="x", at="t")
  assert_eq(file_places(cs, swap), [("c1", "B", "C3")])
  // 消して同じ名前で足したシートのコメントは、足した名前で書く（ディスクの同じ名前のシートとは別）
  let readd : Array[@comment.BookEdit] = [
    Sheet(Delete(name="A")),
    Sheet(Add(name="A")),
  ]
  let cs = @comment.Comments::new()
  let _ = cs.add(sheet="A", range=range("C3"), text="x", at="t")
  assert_eq(file_places(cs, readd), [("c1", "A", "C3")])
}

///|
test "シートの削除: ディスクのコメントは保存まで元の名前で書き、保存の後に足したコメントはすぐ消える" {
  let cs = on_disk("S")
  let _ = cs.add(sheet="S", range=range("B2"), text="y", at="t")
  let _ = cs.set_resolved("c1", true)
  let _ = cs.set_resolved("c2", true)
  let unsaved : Array[@comment.BookEdit] = [
    Sheet(Rename(from="S", to="T")),
    Sheet(Delete(name="T")),
  ]
  let _ = cs.edit_sheet(Rename(from="S", to="T"))
  assert_eq(cs.edit_sheet(Delete(name="T")), ["c1", "c2"])
  assert_eq(cs.items.length(), 0)
  assert_eq(file_places(cs, unsaved), [("c1", "S", "A1")])
  cs.saved([][:])
  assert_eq(file_places(cs, []), [])
}

///|
test "saved: ファイルの名前を今の名前に揃え、残った編集は保存していない編集として逆にたどる" {
  let cases : Array[(Array[@comment.BookEdit], (String, String))] = [
    ([], ("T", "A1")),
    ([Sheet(Rename(from="T", to="U"))], ("T", "A1")),
    (
      [
        Lines("T", Insert(axis=Rows, at=0, count=1, across=Whole)),
        Sheet(Rename(from="T", to="U")),
      ],
      ("T", "A1"),
    ),
  ]
  for i, c in cases {
    let (rest, want) = c
    let cs = on_disk("S")
    let _ = cs.edit_sheet(Rename(from="S", to="T"))
    for e in rest {
      match e {
        Lines(s, l) => ignore(cs.edit_lines(s, l))
        Sheet(s) => ignore(cs.edit_sheet(s))
      }
    }
    cs.saved(rest[:])
    assert_eq(file_places(cs, rest), [("c1", want.0, want.1)], msg="case \{i}")
  }
}

///|
/// コメントの（id, シート, 範囲, やりとりの数）を並びの順に。
fn listed(cs : @comment.Comments) -> Array[(String, String, String, Int32)] {
  cs.items.map(c => (c.id, c.sheet, c.range.to_a1(), c.thread.length()))
}

///|
test "undo_delete: 削除で消えたか縮んだコメントを、元の範囲と並びの位置に戻す" {
  // sample は c1 タスク!B3:C5、c2 一覧!A1、c3 タスク!D4
  // (シート, 削除, 消える id, 書き戻す id)
  let cases : Array[(String, @core.LineEdit, Array[String], Array[String])] = [
    (
      "タスク",
      Delete(axis=Rows, at=3, count=1, across=Whole),
      ["c3"],
      ["c1", "c3"],
    ),
    (
      "タスク",
      Delete(axis=Cols, at=1, count=2, across=Whole),
      ["c1"],
      ["c3", "c1"],
    ),
    (
      "タスク",
      Delete(axis=Rows, at=0, count=10, across=Whole),
      ["c1", "c3"],
      ["c1", "c3"],
    ),
    ("一覧", Delete(axis=Rows, at=0, count=1, across=Whole), ["c2"], ["c2"]),
    ("タスク", Delete(axis=Rows, at=20, count=1, across=Whole), [], []),
  ]
  for i, c in cases {
    let cs = sample()
    let before = listed(cs)
    let (removed, d) = cs.delete_lines(c.0, c.1)
    assert_eq(removed, c.2, msg="case \{i}")
    guard c.1 is Delete(axis~, at~, count~, across=Whole) else {
      fail("case \{i}")
    }
    let restored = cs.undo_delete(d, Insert(axis~, at~, count~, across=Whole))
    assert_eq(restored, c.3, msg="case \{i}")
    assert_eq(listed(cs), before, msg="case \{i}")
  }
}

///|
test "undo_delete: 削除の後に動かしたコメントの範囲は戻さず、書き足したやりとりは残す" {
  let cs = sample()
  // 4 行目を消すと c1 は B3:C4 に縮み、c3 は消える
  let (_, d) = cs.delete_lines(
    "タスク",
    Delete(axis=Rows, at=3, count=1, across=Whole),
  )
  let _ = cs.say("c1", by=Human, text="追記", at="t5")
  let _ = cs.move_range({
    from_sheet: "一覧",
    from: range("A1"),
    to_sheet: "一覧",
    to: range("E1").start,
  })
  let (_, d2) = cs.delete_lines(
    "一覧",
    Delete(axis=Cols, at=4, count=1, across=Whole),
  )
  // c2 は E1 に動いてから消えた。先に c2 の削除を戻してから、c1 と c3 の削除を戻す
  assert_eq(
    cs.undo_delete(d2, Insert(axis=Cols, at=4, count=1, across=Whole)),
    ["c2"],
  )
  assert_eq(cs.undo_delete(d, Insert(axis=Rows, at=3, count=1, across=Whole)), [
    "c1", "c3",
  ])
  assert_eq(listed(cs), [
    ("c1", "タスク", "B3:C5", 3),
    ("c2", "一覧", "E1", 1),
    ("c3", "タスク", "D4", 1),
  ])
  // 縮んだ後に動かしたコメントは、元の範囲に戻さず、足した行に合わせてずらすだけ
  let cs = sample()
  let (_, d) = cs.delete_lines(
    "タスク",
    Delete(axis=Rows, at=3, count=1, across=Whole),
  )
  let _ = cs.move_range({
    from_sheet: "タスク",
    from: range("B3:C4"),
    to_sheet: "タスク",
    to: range("B7").start,
  })
  assert_eq(cs.undo_delete(d, Insert(axis=Rows, at=3, count=1, across=Whole)), [
    "c3",
  ])
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("B8:C9"))
}

///|
test "undo_delete: 戻したディスクのコメントは、保存の前も後もファイルに 1 回だけディスクの番地で書く" {
  let del : @core.LineEdit = Delete(axis=Rows, at=0, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  // 保存しないで戻す: ディスクの xlsx にはまだその行がある
  let cs = on_disk("S")
  let (_, d) = cs.delete_lines("S", del)
  let _ = cs.undo_delete(d, ins)
  assert_eq(
    file_places(cs, [del, ins].map(e => @comment.BookEdit::Lines("S", e))),
    [("c1", "S", "A1")],
  )
  // 削除の後に保存してから戻す: ディスクの xlsx にその行は無く、保存していない挿入の行にだけある
  let cs = on_disk("S")
  let (_, d) = cs.delete_lines("S", del)
  cs.saved([][:])
  let _ = cs.undo_delete(d, ins)
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A1"))
  let file = @comment.Comments::parse(
    cs.to_file_json([@comment.BookEdit::Lines("S", ins)][:]).stringify(),
  )
  assert_eq(file.items.map(c => (c.id, c.range.to_a1(), c.snapped)), [
    ("c1", "A1", true),
  ])
}

///|
test "resolved_payload: 解決の知らせは、kind が resolved で、場所だけを持つ" {
  let cs = sample()
  let p = cs.get("c1").unwrap().resolved_payload(book="/w/b.xlsx", at="now")
  assert_eq(p, {
    "at": "now",
    "kind": "resolved",
    "id": "c1",
    "book": "/w/b.xlsx",
    "sheet": "タスク",
    "range": "B3:C5",
  })
}

///|
test "unsent_asks: 届いていない頼みは、解決しておらず最後が人の文のものだけ" {
  let cs = @comment.Comments::new()
  let a = cs.add(
    sheet="S",
    range=@core.Range::parse("A1").unwrap(),
    text="a",
    at="t",
  )
  let b = cs.add(
    sheet="S",
    range=@core.Range::parse("B1").unwrap(),
    text="b",
    at="t",
  )
  let c = cs.add(
    sheet="S",
    range=@core.Range::parse("C1").unwrap(),
    text="c",
    at="t",
  )
  let d = cs.add(
    sheet="S",
    range=@core.Range::parse("D1").unwrap(),
    text="d",
    at="t",
  )
  for id in [a.id, b.id, c.id] {
    let _ = cs.set_unsent(id, true)
  }
  // 解決した頼みは送り直さない
  let _ = cs.set_resolved(b.id, true)
  // Claude の返事が付けば unsent は外れる
  let _ = cs.say(c.id, by=Claude, text="x", at="t")
  ignore(d)
  assert_eq(cs.unsent_asks().map(x => x.id), [a.id])
}
