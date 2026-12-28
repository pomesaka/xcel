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
  let _ = cs.say("c1", Claude(at="t2", text="担当の列です", changed=[]))
  let _ = cs.add(
    sheet="一覧",
    range=range("A1"),
    text="確かめて",
    at="t3",
  )
  let _ = cs.record_delivery("c2", false)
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
    ("say の空", () => ignore(cs.say("c1", Human(at="t", text="")))),
    (
      "無い id",
      () => ignore(cs.say("c9", Claude(at="t", text="x", changed=[]))),
    ),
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
  assert_eq(
    cs.say("c2", Claude(at="t", text="見ました", changed=[])).unsent,
    false,
  )
  assert_eq(cs.say("c3", Human(at="t", text="まだ")).resolved, false)
}

///|
test "payload: text は最後の人の文、thread はそれより前" {
  let cs = sample()
  let _ = cs.say("c1", Human(at="t3", text="ありがとう、次は？"))
  let _ = cs.say("c1", Claude(at="t4", text="次はこれ", changed=[]))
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
  let unsaved : Array[@core.BookEdit] = [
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
  let unsaved : Array[@core.BookEdit] = [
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
  let unsaved : Array[@core.BookEdit] = [Lines("S", del)]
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
  unsaved : Array[@core.BookEdit],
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
      Add(..) | Delete(..) | Move(..) => edit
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
  let cases : Array[(Array[@core.BookEdit], String, (String, String))] = [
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
      cs.apply(e) |> ignore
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
  let swap : Array[@core.BookEdit] = [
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
  let readd : Array[@core.BookEdit] = [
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
  let unsaved : Array[@core.BookEdit] = [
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
  let cases : Array[(Array[@core.BookEdit], (String, String))] = [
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
      cs.apply(e) |> ignore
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
    let restored = cs.undo_delete(
      d,
      Insert(axis~, at~, count~, across=Whole),
      saved_since=false,
    )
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
  let _ = cs.say("c1", Human(at="t5", text="追記"))
  let _ = cs.apply(
    Move({
      from_sheet: "一覧",
      from: range("A1"),
      to_sheet: "一覧",
      to: range("E1").start,
    }),
  )
  let (_, d2) = cs.delete_lines(
    "一覧",
    Delete(axis=Cols, at=4, count=1, across=Whole),
  )
  // c2 は E1 に動いてから消えた。先に c2 の削除を戻してから、c1 と c3 の削除を戻す
  assert_eq(
    cs.undo_delete(
      d2,
      Insert(axis=Cols, at=4, count=1, across=Whole),
      saved_since=false,
    ),
    ["c2"],
  )
  assert_eq(
    cs.undo_delete(
      d,
      Insert(axis=Rows, at=3, count=1, across=Whole),
      saved_since=false,
    ),
    ["c1", "c3"],
  )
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
  let _ = cs.apply(
    Move({
      from_sheet: "タスク",
      from: range("B3:C4"),
      to_sheet: "タスク",
      to: range("B7").start,
    }),
  )
  assert_eq(
    cs.undo_delete(
      d,
      Insert(axis=Rows, at=3, count=1, across=Whole),
      saved_since=false,
    ),
    ["c3"],
  )
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("B8:C9"))
}

///|
test "undo_delete: 戻したディスクのコメントは、保存の前も後もファイルに 1 回だけディスクの番地で書く" {
  let del : @core.LineEdit = Delete(axis=Rows, at=0, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  // 保存しないで戻す: ディスクの xlsx にはまだその行がある
  let cs = on_disk("S")
  let (_, d) = cs.delete_lines("S", del)
  let _ = cs.undo_delete(d, ins, saved_since=false)
  assert_eq(
    file_places(cs, [del, ins].map(e => @core.BookEdit::Lines("S", e))),
    [("c1", "S", "A1")],
  )
  // 削除の後に保存してから戻す: ディスクの xlsx にその行は無く、保存していない挿入の行にだけある
  let cs = on_disk("S")
  let (_, d) = cs.delete_lines("S", del)
  cs.saved([][:])
  let _ = cs.undo_delete(d, ins, saved_since=true)
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("A1"))
  let file = @comment.Comments::parse(
    cs.to_file_json([@core.BookEdit::Lines("S", ins)][:]).stringify(),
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
    let _ = cs.record_delivery(id, false)
  }
  // 解決した頼みは送り直さない
  let _ = cs.set_resolved(b.id, true)
  // Claude の返事が付けば unsent は外れる
  let _ = cs.say(c.id, Claude(at="t", text="x", changed=[]))
  ignore(d)
  assert_eq(cs.unsent_asks().map(x => x.id), [a.id])
}

///|
/// S の A1 に人の文、Claude の返事が S!D6:D8、T!B2、T!C5:D5 を変えたコメント c1。
fn with_changed() -> @comment.Comments raise {
  let cs = @comment.Comments::new()
  let _ = cs.add(sheet="S", range=range("A1"), text="直して", at="t1")
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("S", range("D6:D8")),
      @comment.ChangedRange::new("T", range("B2")),
      @comment.ChangedRange::new("T", range("C5:D5")),
    ]),
  )
  cs
}

///|
/// c1 の最後の返事の変えた範囲（シート!範囲）。
fn changed_of(cs : @comment.Comments) -> Array[String] {
  match cs.get("c1").unwrap().thread.last() {
    Some(Claude(changed~, ..)) =>
      changed.map(x => x.sheet + "!" + x.range.to_a1())
    _ => []
  }
}

///|
test "返事の変えた範囲: ファイルの形に書いて読み直すと同じで、空なら changed を書かない" {
  let cs = with_changed()
  let _ = cs.say("c1", Human(at="t3", text="ありがとう"))
  let _ = cs.say(
    "c1",
    Claude(at="t4", text="どういたしまして", changed=[]),
  )
  let back = @comment.Comments::parse(cs.to_json().stringify())
  assert_eq(back.to_json(), cs.to_json())
  assert_eq(changed_of(with_changed()), ["S!D6:D8", "T!B2", "T!C5:D5"])
  let thread = cs.get("c1").unwrap().to_json().stringify()
  // changed を持つのは 2 件目の返事だけ
  assert_eq(
    thread.contains("\"changed\":[{\"sheet\":\"S\",\"range\":\"D6:D8\"}"),
    true,
  )
  assert_eq(thread.contains("\"text\":\"どういたしまして\"}"), true)
  // changed の無い前の版のファイルは、変えた範囲の無い返事として読む
  let old = @comment.Comments::parse(
    (
      {
        "version": 1,
        "comments": [
          {
            "id": "c1",
            "sheet": "S",
            "range": "A1",
            "thread": [
              { "by": "human", "at": "t", "text": "x" },
              { "by": "claude", "at": "t", "text": "y" },
            ],
          },
        ],
      } : Json).stringify(),
  )
  assert_eq(
    old.get("c1").unwrap().thread[1],
    Claude(at="t", text="y", changed=[]),
  )
}

///|
test "返事の変えた範囲: 形の違うファイルは断る" {
  let file = (msg : Json) => {
    (
      {
        "version": 1,
        "comments": [
          {
            "id": "c1",
            "sheet": "S",
            "range": "A1",
            "thread": [{ "by": "human", "at": "t", "text": "x" }, msg],
          },
        ],
      } : Json).stringify()
  }
  let cases : Array[(String, Json, String)] = [
    (
      "人の文に changed",
      {
        "by": "human",
        "at": "t",
        "text": "y",
        "changed": [{ "sheet": "S", "range": "A1" }],
      },
      "コメント c1 の人の文に changed がある（変えた範囲を持つのは Claude の返事だけ）",
    ),
    (
      "範囲が読めない",
      {
        "by": "claude",
        "at": "t",
        "text": "y",
        "changed": [{ "sheet": "S", "range": "A1:" }],
      },
      "コメント c1 の返事の changed の範囲が読めない: A1:",
    ),
    (
      "シートが空",
      {
        "by": "claude",
        "at": "t",
        "text": "y",
        "changed": [{ "sheet": "", "range": "A1" }],
      },
      "コメント c1 の返事の changed の形が違う（{\"sheet\", \"range\"} でない）",
    ),
    (
      "配列でない",
      { "by": "claude", "at": "t", "text": "y", "changed": "A1" },
      "コメント c1 の返事の changed が配列でない",
    ),
  ]
  for c in cases {
    let got = try {
      @comment.Comments::parse(file(c.1)) |> ignore
      "読めた"
    } catch {
      @comment.CommentError(m) => m
    }
    assert_eq((c.0, got), (c.0, c.2))
  }
}

///|
test "返事の変えた範囲: ブックの編集で、コメントの範囲と同じ決まりでずらし、消えた範囲だけを落とす" {
  let mv = (from : String, to : String) => {
    let m : @core.RangeMove = {
      from_sheet: "T",
      from: range(from),
      to_sheet: "T",
      to: range(to).start,
    }
    m
  }
  // (名前, 編集。返すのは消えたか動いたコメントの id, c1 の範囲, 変えた範囲)
  let cases : Array[
    (String, (@comment.Comments) -> Array[String], String, Array[String]),
  ] = [
    (
      "T の行の挿入は T の範囲だけをずらす（コメントは S）",
      cs => cs.edit_lines("t", Insert(axis=Rows, at=0, count=2, across=Whole)),
      "A1",
      ["S!D6:D8", "T!B4", "T!C7:D7"],
    ),
    (
      "列の削除で縮む",
      cs => cs.edit_lines("T", Delete(axis=Cols, at=3, count=1, across=Whole)),
      "A1",
      ["S!D6:D8", "T!B2", "T!C5"],
    ),
    (
      "行の削除で全部消えた範囲だけを落とし、コメントとやりとりは残す",
      cs => cs.edit_lines("T", Delete(axis=Rows, at=1, count=1, across=Whole)),
      "A1",
      ["S!D6:D8", "T!C4:D4"],
    ),
    (
      "S の行の挿入はコメントの範囲も変えた範囲もずらす（返すのは消えた id だけ）",
      cs => cs.edit_lines("S", Insert(axis=Rows, at=0, count=1, across=Whole)),
      "A2",
      ["S!D7:D9", "T!B2", "T!C5:D5"],
    ),
    (
      "移動は全部が元の範囲の中の範囲だけを動かし、変えた範囲だけが動いたコメントの id も返す",
      cs => cs.apply(Move(mv("A1:C5", "F1"))).moved,
      "A1",
      ["S!D6:D8", "T!G2", "T!C5:D5"],
    ),
    (
      "並べ替えは 1 行の中で列が範囲の中の範囲を行と一緒に動かす",
      cs => {
        cs.sort_rows({ sheet: "T", range: range("A2:D5"), rows: [4, 2, 3, 1], })
      },
      "A1",
      ["S!D6:D8", "T!B5", "T!C2:D2"],
    ),
    (
      "シートの名前の変更で付け替える",
      cs => cs.edit_sheet(Rename(from="t", to="Two")),
      "A1",
      ["S!D6:D8", "Two!B2", "Two!C5:D5"],
    ),
    (
      "シートの削除でそのシートの範囲だけを落とす",
      cs => cs.edit_sheet(Delete(name="T")),
      "A1",
      ["S!D6:D8"],
    ),
  ]
  for c in cases {
    let cs = with_changed()
    let ids = (c.1)(cs)
    assert_eq(
      (c.0, ids, cs.get("c1").map(x => x.range.to_a1()), changed_of(cs)),
      (
        c.0,
        // 行と列とシートの編集は消えたコメントの id を、移動と並べ替えは動いたコメントの id を返す
        if c.0.has_prefix("移動") || c.0.has_prefix("並べ替え") {
          ["c1"]
        } else {
          []
        },
        Some(c.2),
        c.3,
      ),
    )
  }
}

///|
test "返事の変えた範囲: 削除を元に戻すと、落ちたか縮んだ範囲も戻る" {
  let cs = with_changed()
  let del : @core.LineEdit = Delete(axis=Rows, at=1, count=4, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=1, count=4, across=Whole)
  let (_, d) = cs.delete_lines("T", del)
  assert_eq(changed_of(cs), ["S!D6:D8"])
  let _ = cs.undo_delete(d, ins, saved_since=false)
  assert_eq(changed_of(cs), ["S!D6:D8", "T!B2", "T!C5:D5"])
  // 削除の後にほかの編集で変わった並びは戻さない（足した行の分だけずれる）
  let cs = with_changed()
  let (_, d) = cs.delete_lines(
    "T",
    Delete(axis=Cols, at=3, count=1, across=Whole),
  )
  let _ = cs.edit_lines("T", Insert(axis=Rows, at=0, count=1, across=Whole))
  let _ = cs.undo_delete(
    d,
    Insert(axis=Cols, at=3, count=1, across=Whole),
    saved_since=false,
  )
  assert_eq(changed_of(cs), ["S!D6:D8", "T!B3", "T!C6"])
}

///|
test "返事の変えた範囲: 1 行の削除と元に戻すは、どの行でも元と同じに戻す" {
  for at in 0..<10 {
    let cs = with_changed()
    let before = cs.to_json()
    let (_, d) = cs.delete_lines(
      "T",
      Delete(axis=Rows, at~, count=1, across=Whole),
    )
    let _ = cs.undo_delete(
      d,
      Insert(axis=Rows, at~, count=1, across=Whole),
      saved_since=false,
    )
    assert_eq((at, cs.to_json()), (at, before))
  }
}

///|
test "返事の変えた範囲: ファイルにはディスクの xlsx の番地で書き、保存で今の番地に揃える" {
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=1, across=Whole)
  let file = (cs : @comment.Comments, unsaved : Array[@core.BookEdit]) => {
    changed_of(
      @comment.Comments::parse(cs.to_file_json(unsaved[:]).stringify()),
    )
  }
  // 保存の後に書いた返事は、保存していない編集を逆にたどる
  let cs = with_changed()
  let _ = cs.edit_lines("T", ins)
  let unsaved : Array[@core.BookEdit] = [Lines("T", ins)]
  assert_eq(changed_of(cs), ["S!D6:D8", "T!B3", "T!C6:D6"])
  assert_eq(file(cs, unsaved), ["S!D6:D8", "T!B2", "T!C5:D5"])
  // 保存したら今の番地。その後の保存していない名前の変更は、ディスクの名前で書く
  cs.saved([][:])
  assert_eq(file(cs, []), ["S!D6:D8", "T!B3", "T!C6:D6"])
  let _ = cs.edit_sheet(Rename(from="T", to="Two"))
  assert_eq(changed_of(cs), ["S!D6:D8", "Two!B3", "Two!C6:D6"])
  assert_eq(file(cs, [Sheet(Rename(from="T", to="Two"))]), [
    "S!D6:D8", "T!B3", "T!C6:D6",
  ])
  // ファイルから読んだ返事の範囲はディスクの番地を持つので、保存していない行の挿入の後もディスクの番地で書く
  let back = @comment.Comments::parse(with_changed().to_json().stringify())
  let _ = back.edit_lines("S", ins)
  assert_eq(changed_of(back), ["S!D7:D9", "T!B2", "T!C5:D5"])
  assert_eq(file(back, [Lines("S", ins)]), ["S!D6:D8", "T!B2", "T!C5:D5"])
}

///|
test "返事の変えた範囲: 削除と元に戻すの間に保存しても、縮んだか落ちた範囲を戻す" {
  let cs = with_changed()
  let (_, d) = cs.delete_lines(
    "T",
    Delete(axis=Rows, at=1, count=4, across=Whole),
  )
  cs.saved([][:])
  let _ = cs.undo_delete(
    d,
    Insert(axis=Rows, at=1, count=4, across=Whole),
    saved_since=true,
  )
  assert_eq(changed_of(cs), ["S!D6:D8", "T!B2", "T!C5:D5"])
}

///|
test "返事の変えた範囲: 消えて保存を待つコメントの、保存の後に足した範囲は、ファイルに書かない" {
  // c1 は保存の前からあるコメント（ディスクの番地を持つ）で、返事は保存の後に書いた（Added）
  let cs = @comment.Comments::parse(
    (
      {
        "version": 1,
        "comments": [
          {
            "id": "c1",
            "sheet": "S",
            "range": "A1",
            "thread": [{ "by": "human", "at": "t", "text": "x" }],
          },
        ],
      } : Json).stringify(),
  )
  let _ = cs.say(
    "c1",
    Claude(at="t2", text="直した", changed=[
      @comment.ChangedRange::new("T", range("B2")),
    ]),
  )
  let del : @core.LineEdit = Delete(axis=Rows, at=0, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=0, count=3, across=Whole)
  let _ = cs.edit_lines("S", del)
  let _ = cs.edit_lines("T", ins)
  let unsaved : Array[@core.BookEdit] = [Lines("S", del), Lines("T", ins)]
  let file = cs.to_file_json(unsaved[:]).stringify()
  assert_eq(file.contains("\"id\":\"c1\""), true)
  assert_eq(file.contains("changed"), false)
}

///|
/// Comments::apply_with_undo は、行か列の削除と範囲の移動にだけ元に戻す控えを付け、ずらし方は Comments::apply と同じ。
test "apply_with_undo は、行か列の削除と範囲の移動にだけ控えを付け、apply と同じにずらす" {
  let del : @core.LineEdit = Delete(axis=Rows, at=3, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=3, count=1, across=Whole)
  // (編集, 控えが付くか)
  let cases : Array[(@core.BookEdit, Bool)] = [
    (Lines("タスク", del), true),
    (
      Lines(
        "タスク",
        Delete(axis=Rows, at=3, count=1, across=Band(first=1, last=2)),
      ),
      true,
    ),
    (Lines("タスク", ins), false),
    (
      Lines(
        "タスク",
        Insert(axis=Rows, at=3, count=1, across=Band(first=1, last=2)),
      ),
      false,
    ),
    (Sheet(Add(name="新")), false),
    (Sheet(Delete(name="一覧")), false),
    (
      Sort({ sheet: "タスク", range: range("B3:C5"), rows: [2, 0, 1], }),
      false,
    ),
    (Sheet(Rename(from="タスク", to="T")), false),
    (
      Move({
        from_sheet: "タスク",
        from: range("B2:C4"),
        to_sheet: "タスク",
        to: { row: 9, col: 5, },
      }),
      true,
    ),
  ]
  for i, c in cases {
    let (edit, undoable) = c
    let a = sample()
    let b = sample()
    let (shift, d) = a.apply_with_undo(edit)
    assert_eq(shift, b.apply(edit), msg="case \{i}")
    assert_eq(listed(a), listed(b), msg="case \{i}")
    assert_eq(d is Some(_), undoable, msg="case \{i}")
  }
  // 控えで元に戻せる
  let cs = sample()
  let before = listed(cs)
  let (shift, d) = cs.apply_with_undo(Lines("タスク", del))
  assert_eq(shift.removed, ["c3"])
  guard d is Some(Deleted(d)) else { fail("削除の控えが無い") }
  cs.undo_delete(d, ins, saved_since=false) |> ignore
  assert_eq(listed(cs), before)
}

///|
/// 範囲の移動を元に戻すと、セルと一緒に戻るコメントと、残るコメント。A1:B2 を E1 へ動かし、元に戻す。
test "undo_move は、移動で動いたものと移動の後に動いた先へ足したものをセルと一緒に戻し、もとから先にあったものは残す" {
  // (コメントの範囲, 返事の変えた範囲, コメントを足すのは移動の後か, 返事を足すのは移動の後か,
  //  元に戻した後のコメントの範囲, 返事の変えた範囲, 元に戻すで動いたか)
  let cases : Array[(String, String, Bool, Bool, String, String, Bool)] = [
    // 移動で動いたもの: セルと一緒に戻る
    ("A1", "A2", false, false, "A1", "A2", true),
    // 移動の後に、動いた先のセルへ足したもの: セルと一緒に戻る
    ("E1", "F2", true, true, "A1", "B2", true),
    // 移動の前から先の範囲にあったもの: 動かない
    ("E1", "E2", false, false, "E1", "E2", false),
    // 先の範囲の外のコメントへ、移動の後に動いた先の範囲を返事で足したもの: 返事だけが戻る
    ("G5", "F1", false, true, "G5", "B1", true),
    // 移動で動いたコメントの返事が、移動の前から先の範囲にあったセルを指す: コメントは戻り、返事は残る
    ("A1", "E2", false, false, "A1", "E2", true),
    // 移動の前から先の範囲にあったコメントへ、移動の後に動いた先の範囲を返事で足したもの: コメントは残り、返事は戻る
    ("E1", "F1", false, true, "E1", "B1", true),
    // 移動の後に、空いた元の範囲へ足したもの: 逆向きの移動の先にあるので動かない
    ("A1", "A2", true, true, "A1", "A2", false),
  ]
  for i, c in cases {
    let (at, changed_at, comment_after, reply_after, want, want_changed, moves) = c
    let cs = @comment.Comments::new()
    let mv : @core.RangeMove = {
      from_sheet: "S",
      from: range("A1:B2"),
      to_sheet: "S",
      to: { row: 0, col: 4, },
    }
    let add = () => {
      cs.add(sheet="S", range=range(at), text="x", at="t") |> ignore
    }
    let reply = () => {
      let _ = cs.say(
        "c1",
        Claude(at="t", text="直した", changed=[
          @comment.ChangedRange::new("S", range(changed_at)),
        ]),
      )
    }
    if !comment_after {
      add()
    }
    if !reply_after {
      reply()
    }
    let (_, undo) = cs.apply_with_undo(Move(mv))
    guard undo is Some(Moved(m)) else { fail("移動の控えが無い") }
    if comment_after {
      add()
    }
    if reply_after {
      reply()
    }
    let moved = cs.undo_move(m)
    let comment = cs.get("c1").unwrap()
    guard comment.thread[1] is Claude(changed~, ..) else {
      fail("返事が無い")
    }
    assert_eq(
      (comment.range.to_a1(), changed.map(x => x.range.to_a1())),
      (want, [want_changed]),
      msg="case \{i}",
    )
    // 範囲か返事の変えた範囲が動いたコメントの id を返す
    assert_eq(moved, if moves { ["c1"] } else { [] }, msg="case \{i}")
  }
}

///|
test "Comment::turn: 解決、届いたか、最後の文から番を決める。waiting と unsent_asks も同じ決まり" {
  // (解決, 届いていない, 最後に Claude が返したか, 番)
  let cases : Array[(Bool, Bool, Bool, @comment.Turn)] = [
    (false, false, false, Waiting),
    (false, true, false, Undelivered),
    (false, false, true, Answered),
    (true, false, false, Resolved),
    (true, true, false, Resolved),
    (true, false, true, Resolved),
  ]
  for c in cases {
    let cs = @comment.Comments::new()
    let id = cs.add(sheet="S", range=range("A1"), text="見て", at="t0").id
    let _ = cs.record_delivery(id, !c.1)
    if c.2 {
      let _ = cs.say(id, Claude(at="t1", text="見ました", changed=[]))
    }
    let _ = cs.set_resolved(id, c.0)
    let comment = cs.get(id).unwrap()
    let msg = "\{c.0} \{c.1} \{c.2}"
    assert_eq(comment.turn(), c.3, msg~)
    assert_eq(comment.waiting(), c.3 == Waiting, msg~)
    assert_eq(cs.unsent_asks().length() == 1, c.3 == Undelivered, msg~)
  }
}

///|
/// 削除を元に戻した後に、ファイルへ書く返事の変えた範囲（シート!範囲）の並び。
fn file_changed(
  cs : @comment.Comments,
  unsaved : Array[@core.BookEdit],
) -> Array[String] {
  guard cs.to_file_json(unsaved[:]) is { "comments": [c, ..], .. } else {
    abort("コメントが無い")
  }
  guard c is { "thread": [_, { "changed": Array(changed), .. }, ..], .. } else {
    return []
  }
  changed.map(x => {
    guard x is { "sheet": String(s), "range": String(r), .. } else {
      abort("変えた範囲の形が違う")
    }
    "\{s}!\{r}"
  })
}

///|
/// 行の削除を元に戻すと、返事の変えた範囲は削除の前の範囲に戻る。ファイルに書く番地は、ディスクの xlsx に合わせる。
/// 削除の後に保存していなければ、ディスクは削除の前の形。保存していれば削除の後の形で、元に戻す挿入は保存していない。
test "undo_delete の後にファイルへ書く返事の変えた範囲は、削除の後に保存したかでディスクの番地に合わせる" {
  let del : @core.LineEdit = Delete(axis=Rows, at=2, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=2, count=1, across=Whole)
  // (返事の変えた範囲, 削除の後に保存したか, ファイルに書く番地)
  let cases : Array[(String, Bool, String)] = [
    // 削除で縮んだ（A5 が A4 に）範囲
    ("A5", false, "S!A5"),
    ("A5", true, "S!A4"),
    // 削除で消えた（A3）範囲。保存していなければディスクにまだある。保存していればディスクにその行は無く、
    // 戻す挿入の行は保存していないので、直前の行に寄せて書く（足したコメントと同じ place_on_disk）
    ("A3", false, "S!A3"),
    ("A3", true, "S!A2"),
  ]
  for i, c in cases {
    let (changed_at, saved_after, want) = c
    let cs = @comment.Comments::new()
    let id = cs.add(sheet="S", range=range("A1"), text="x", at="t").id
    let _ = cs.say(
      id,
      Claude(at="t", text="直した", changed=[
        @comment.ChangedRange::new("S", range(changed_at)),
      ]),
    )
    cs.saved([][:])
    let (_, undo) = cs.apply_with_undo(Lines("S", del))
    guard undo is Some(Deleted(d)) else { fail("削除の控えが無い") }
    if saved_after {
      cs.saved([][:])
    }
    cs.undo_delete(d, ins, saved_since=saved_after) |> ignore
    let unsaved : Array[@core.BookEdit] = if saved_after {
      [Lines("S", ins)]
    } else {
      [Lines("S", del), Lines("S", ins)]
    }
    assert_eq(file_changed(cs, unsaved), [want], msg="case \{i}")
  }
}

///|
/// 今の振る舞いを固める。範囲の移動と並べ替えは、保存していない編集に入っていても逆にたどらず、今の番地で書く
/// （place_on_disk の FIXME。サーバーは今、移動と並べ替えを渡さない）。
test "to_file_json: 保存していない範囲の移動と並べ替えは、今は逆にたどらず今の番地で書く（FIXME）" {
  let mv : @core.RangeMove = {
    from_sheet: "S",
    from: range("A1:A2"),
    to_sheet: "S",
    to: range("E1").start,
  }
  let sort : @core.RowOrder = {
    sheet: "S",
    range: range("E1:E2"),
    rows: [1, 0],
  }
  // (保存していない編集, 書く番地)
  let cases : Array[(Array[@core.BookEdit], String)] = [
    ([Move(mv)], "E2"),
    ([Sort(sort)], "E2"),
  ]
  for i, c in cases {
    let cs = @comment.Comments::new()
    let _ = cs.add(sheet="S", range=range("E2"), text="足した", at="t")
    let back = @comment.Comments::parse(cs.to_file_json(c.0[:]).stringify())
    assert_eq(back.get("c1").unwrap().range.to_a1(), c.1, msg="case \{i}")
  }
}

///|
/// 別のシートへの移動を元に戻す。控えに残すかは、シートも見て決める。S!A1:B2 を T!E1 へ動かし、元に戻す。
test "undo_move は、別のシートへの移動でも、移動の前から先にあったものだけを残す" {
  let cs = @comment.Comments::new()
  let mv : @core.RangeMove = {
    from_sheet: "S",
    from: range("A1:B2"),
    to_sheet: "T",
    to: { row: 0, col: 4, },
  }
  // c1 は動かす範囲に、c2 は先のシートの先の範囲にある
  let _ = cs.add(sheet="S", range=range("A1"), text="動く", at="t")
  let _ = cs.add(sheet="T", range=range("E1"), text="先にある", at="t")
  let (_, undo) = cs.apply_with_undo(Move(mv))
  guard undo is Some(Moved(m)) else { fail("移動の控えが無い") }
  // 移動の後に、元のシートの先と同じ番地（c3）と、動いた先のセル（c4）へ足す。c3 は、シートを見ずに先の範囲と
  // 見れば、元に戻すで A1 へ動いてしまう
  let _ = cs.add(sheet="S", range=range("E1"), text="関わらない", at="t")
  let _ = cs.add(sheet="T", range=range("F2"), text="後から", at="t")
  let moved = cs.undo_move(m)
  let place = (id : String) => {
    let c = cs.get(id).unwrap()
    "\{c.sheet}!\{c.range.to_a1()}"
  }
  assert_eq(["c1", "c2", "c3", "c4"].map(place), [
    "S!A1", "T!E1", "S!E1", "S!B2",
  ])
  assert_eq(moved, ["c1", "c4"])
}

///|
/// 保存していない行の削除で消えた返事の変えた範囲は、保存するまでディスクの番地でファイルに書く（コメントの gone と
/// 同じ）。ディスクの xlsx にはまだその行があるので、保存の前に起動し直しても戻る。保存すれば書かない。
test "to_file_json: 保存していない削除で消えた返事の変えた範囲は、保存するまでディスクの番地で書く" {
  let del : @core.LineEdit = Delete(axis=Rows, at=2, count=1, across=Whole)
  let cs = @comment.Comments::new()
  let id = cs.add(sheet="S", range=range("A1"), text="x", at="t").id
  let _ = cs.say(
    id,
    Claude(at="t", text="直した", changed=[
      @comment.ChangedRange::new("S", range("A2")),
      @comment.ChangedRange::new("S", range("A3")),
      @comment.ChangedRange::new("S", range("A5")),
    ]),
  )
  cs.saved([][:])
  cs.apply(Lines("S", del)) |> ignore
  let unsaved : Array[@core.BookEdit] = [Lines("S", del)]
  assert_eq(file_changed(cs, unsaved), ["S!A2", "S!A3", "S!A5"])
  cs.saved([][:])
  assert_eq(file_changed(cs, []), ["S!A2", "S!A4"])
}

///|
/// 同じ返事の変えた範囲が、保存の前の 2 回の削除でそれぞれ消えても、ファイルには元の並びで書く。
test "to_file_json: 2 回の削除で消えた返事の変えた範囲も、元の並びで書く" {
  let del : @core.LineEdit = Delete(axis=Rows, at=1, count=1, across=Whole)
  let cs = @comment.Comments::new()
  let id = cs.add(sheet="S", range=range("A1"), text="x", at="t").id
  let _ = cs.say(
    id,
    Claude(at="t", text="直した", changed=[
      @comment.ChangedRange::new("S", range("A2")),
      @comment.ChangedRange::new("S", range("A3")),
      @comment.ChangedRange::new("S", range("A4")),
    ]),
  )
  cs.saved([][:])
  cs.apply(Lines("S", del)) |> ignore
  cs.apply(Lines("S", del)) |> ignore
  assert_eq(file_changed(cs, [Lines("S", del), Lines("S", del)]), [
    "S!A2", "S!A3", "S!A4",
  ])
}

///|
/// 範囲が全部消えたコメント（保存するまでファイルに残す）の、同じ削除で消えた返事の変えた範囲も、ディスクの番地で書く。
test "to_file_json: 削除で消えたコメントの、同じ削除で消えた返事の変えた範囲も書く" {
  let del : @core.LineEdit = Delete(axis=Rows, at=2, count=1, across=Whole)
  let cs = @comment.Comments::new()
  let id = cs.add(sheet="S", range=range("A3"), text="x", at="t").id
  let _ = cs.say(
    id,
    Claude(at="t", text="直した", changed=[
      @comment.ChangedRange::new("S", range("A3")),
    ]),
  )
  cs.saved([][:])
  cs.apply(Lines("S", del)) |> ignore
  let unsaved : Array[@core.BookEdit] = [Lines("S", del)]
  let back = @comment.Comments::parse(cs.to_file_json(unsaved[:]).stringify())
  assert_eq(back.get("c1").map(c => c.range.to_a1()), Some("A3"))
  assert_eq(file_changed(cs, unsaved), ["S!A3"])
}

///|
test "record_delivery: 届かなかった印は、Claude への頼みで終わっているときだけ立ち、届いたら外れる" {
  let cs = @comment.Comments::new()
  let id = cs.add(sheet="S", range=range("A1"), text="見て", at="t0").id
  let now = () => cs.get(id).map(c => (c.unsent, c.turn()))
  // (やりとりに足す文, 届いたか, 印, 番)
  let steps : Array[(@comment.Message?, Bool, Bool, @comment.Turn)] = [
    (None, false, true, Undelivered),
    (None, true, false, Waiting),
    // 届けている間に Claude の返事が来た。届かなかった結果を記しても印は立たない
    (
      Some(Claude(at="t1", text="見ました", changed=[])),
      false,
      false,
      Answered,
    ),
    (Some(Human(at="t2", text="もう一度")), false, true, Undelivered),
    (None, true, false, Waiting),
  ]
  for i, st in steps {
    if st.0 is Some(m) {
      let _ = cs.say(id, m)
    }
    let _ = cs.record_delivery(id, st.1)
    assert_eq(now(), Some((st.2, st.3)), msg="step \{i}")
  }
}

///|
test "from_json: 最後が Claude の返事なら、ファイルの unsent を下ろして読む" {
  // (名前, やりとりの書き手, ファイルの unsent, 読んだ unsent)
  let cases : Array[(String, Array[String], Bool, Bool)] = [
    ("人の文で終わり、印あり", ["human"], true, true),
    (
      "Claude の返事で終わり、印あり",
      ["human", "claude"],
      true,
      false,
    ),
    (
      "人の文で終わり直し、印あり",
      ["human", "claude", "human"],
      true,
      true,
    ),
    ("人の文で終わり、印なし", ["human"], false, false),
  ]
  for c in cases {
    let thread = Json::array(
      c.1.mapi((i, by) => {
        "by": Json::string(by),
        "at": Json::string("t\{i}"),
        "text": "x",
      }),
    )
    let j : Json = {
      "id": "c1",
      "sheet": "S",
      "range": "A1",
      "thread": thread,
      "resolved": false,
      "unsent": Json::boolean(c.2),
    }
    let got = @comment.Comment::from_json(j)
    assert_eq(got.unsent, c.3, msg=c.0)
  }
}

///|
test "open_lost_by: 削除で範囲が全部消える未解決のコメントだけを、コメントの順に返す" {
  let cs = @comment.Comments::new()
  // c1 S!B3:B4、c2 S!B5、c3 S!C3（解決済み）、c4 T!B3
  let _ = cs.add(sheet="S", range=range("B3:B4"), text="a", at="t")
  let _ = cs.add(sheet="S", range=range("B5"), text="b", at="t")
  let _ = cs.add(sheet="S", range=range("C3"), text="c", at="t")
  let _ = cs.set_resolved("c3", true)
  let _ = cs.add(sheet="T", range=range("B3"), text="d", at="t")
  let rows = (at, count) => {
    @core.LineEdit::Delete(axis=Rows, at~, count~, across=Whole)
  }
  // (シート, 編集, 返る id)
  let cases : Array[(String, @core.LineEdit, Array[String])] = [
    // 範囲の高さちょうど（3 行目と 4 行目）
    ("S", rows(2, 2), ["c1"]),
    // 1 行少ないと縮んで残る
    ("S", rows(2, 1), []),
    // 範囲のすぐ下
    ("S", rows(5, 1), []),
    // 2 件。コメントの順
    ("S", rows(2, 3), ["c1", "c2"]),
    // シートの名前は大文字小文字を区別しない
    ("s", rows(4, 1), ["c2"]),
    // ほかのシート
    ("U", rows(2, 3), []),
    // 挿入では消えない
    ("S", Insert(axis=Rows, at=2, count=3, across=Whole), []),
    // 列の削除。B 列を丸ごと
    ("S", Delete(axis=Cols, at=1, count=1, across=Whole), ["c1", "c2"]),
    // セルの削除（帯）。B3:B4 は帯の中、B5 は帯の外の行
    ("S", @core.LineEdit::cells(range("B3:B4"), Up), ["c1"]),
    // 帯の外の列の範囲は入らない
    ("S", @core.LineEdit::cells(range("A3:A4"), Up), []),
  ]
  for i, c in cases {
    assert_eq(cs.open_lost_by(c.0, c.1).map(x => x.id), c.2, msg="case \{i}")
  }
  // 1 回目の削除で消えて保存を待つコメントは、2 回目では入らない
  let _ = cs.delete_lines("S", rows(4, 1))
  assert_eq(cs.open_lost_by("S", rows(4, 1)).map(x => x.id), [])
}

///|
/// thread が人の文 1 つのコメントの JSON。
fn one_comment(id : String, sheet~ : String = "S", range~ : String) -> Json {
  {
    "id": Json::string(id),
    "sheet": Json::string(sheet),
    "range": Json::string(range),
    "thread": [{ "by": "human", "at": "t", "text": "x" }],
  }
}

///|
test "parse: 次に振る id は next_number と残っているコメントの最大の次の大きいほう" {
  // (next_number, ファイルの id, 次に add した id)
  let cases : Array[(Json?, Array[String], String)] = [
    // 前の版のファイル（next_number が無い）は、残っているコメントの最大の次
    (None, ["c2", "c10"], "c11"),
    (None, [], "c1"),
    (None, ["x"], "c1"),
    // ファイルの値が勝つ（消えたコメントの番号を使い回さない）
    (Some(5), ["c2"], "c5"),
    (Some(11), ["c10"], "c11"),
    // 残っているコメントと重なる値（手で書き換えたなど）は、最大の次に上げる
    (Some(10), ["c10"], "c11"),
    (Some(2), ["c10"], "c11"),
    (Some(1), [], "c1"),
  ]
  for i, c in cases {
    let (next, ids, want) = c
    let o : Map[String, Json] = {
      "version": 1,
      "comments": Json::array(
        ids.mapi((k, id) => one_comment(id, range="A\{k + 1}")),
      ),
    }
    if next is Some(n) {
      o["next_number"] = n
    }
    let cs = @comment.Comments::parse(Json::object(o).stringify())
    let got = cs.add(sheet="S", range=range("Z9"), text="y", at="t").id
    assert_eq(got, want, msg="case \{i}")
  }
}

///|
test "parse: next_number が 1 以上の整数でないファイルは断る" {
  let cases : Array[Json] = [0, -1, 1.5, 2147483647, "3", Json::null()]
  for i, n in cases {
    let text = ({ "version": 1, "next_number": n, "comments": [] } : Json).stringify()
    let got = try {
      let _ = @comment.Comments::parse(text)
      "accepted"
    } catch {
      @comment.CommentError(_) => "rejected"
    }
    assert_eq(got, "rejected", msg="case \{i}")
  }
}

///|
/// ファイルに書いて読み直した組（サーバーを起動し直したのと同じ）。
fn reopened(cs : @comment.Comments) -> @comment.Comments raise {
  @comment.Comments::parse(cs.to_file_json([][:]).stringify())
}

///|
test "add: 消えたコメントの id は、保存して読み直しても使い回さない" {
  let rows : @core.LineEdit = Delete(axis=Rows, at=1, count=1, across=Whole)
  // (消し方, 読み直すか, 次に add した id)。初めの組は S!A1 の c1 と S!B2 の c2 で、最大の c2 を消す
  let cases : Array[(String, (@comment.Comments) -> Unit raise, Bool, String)] = [
    (
      "行の削除の後に保存",
      cs => cs.apply(Lines("S", rows)) |> ignore,
      false,
      "c3",
    ),
    (
      "行の削除の後に保存して読み直す",
      cs => cs.apply(Lines("S", rows)) |> ignore,
      true,
      "c3",
    ),
    (
      "解決してシートを削除",
      cs => {
        let _ = cs.set_resolved("c1", true)
        let _ = cs.set_resolved("c2", true)
        cs.apply(Sheet(Delete(name="S"))) |> ignore
      },
      false,
      "c3",
    ),
    (
      "全部消えてから読み直す",
      cs => {
        let _ = cs.set_resolved("c1", true)
        let _ = cs.set_resolved("c2", true)
        cs.apply(Sheet(Delete(name="S"))) |> ignore
      },
      true,
      "c3",
    ),
  ]
  for c in cases {
    let (name, remove, reopen, want) = c
    let cs = @comment.Comments::new()
    let _ = cs.add(sheet="S", range=range("A1"), text="x", at="t")
    cs.saved([][:])
    // c2 は保存の後に足したもの（ディスクの置き場を持たず、消えると gone に残らない）
    let _ = cs.add(sheet="S", range=range("B2"), text="y", at="t")
    remove(cs)
    assert_eq(cs.get("c2"), None, msg=name)
    cs.saved([][:])
    let cs = if reopen { reopened(cs) } else { cs }
    let got = cs.add(sheet="T", range=range("Z9"), text="z", at="t").id
    assert_eq(got, want, msg=name)
  }
}

///|
test "to_file_json: 次に振る id の番号を next_number に書く" {
  let cs = @comment.Comments::new()
  assert_eq(cs.to_file_json([][:]), {
    "version": 1,
    "next_number": 1,
    "comments": [],
  })
  let _ = cs.add(sheet="S", range=range("A1"), text="x", at="t")
  guard cs.to_file_json([][:]) is Object(o) else { fail("object でない") }
  assert_eq(o.get("next_number"), Some(Json::number(2)))
}

///|
test "undo_delete: 同じ id で戻し、次に振る id は下げない" {
  let del : @core.LineEdit = Delete(axis=Rows, at=1, count=1, across=Whole)
  let ins : @core.LineEdit = Insert(axis=Rows, at=1, count=1, across=Whole)
  // (削除と戻しの間に add するか, 戻す前に保存するか, 戻した id, 戻した後に add した id)
  let cases : Array[(Bool, Bool, Array[String], String)] = [
    (false, false, ["c2"], "c3"),
    (true, false, ["c2"], "c4"),
    (false, true, ["c2"], "c3"),
  ]
  for i, c in cases {
    let (add_between, save, want_restored, want) = c
    let cs = @comment.Comments::new()
    let _ = cs.add(sheet="S", range=range("A1"), text="x", at="t")
    let _ = cs.add(sheet="S", range=range("B2"), text="y", at="t")
    let (removed, d) = cs.delete_lines("S", del)
    assert_eq(removed, ["c2"], msg="case \{i}")
    if add_between {
      let _ = cs.add(sheet="S", range=range("D1"), text="z", at="t")
    }
    if save {
      cs.saved([][:])
    }
    assert_eq(
      cs.undo_delete(d, ins, saved_since=save),
      want_restored,
      msg="case \{i}",
    )
    assert_eq(
      cs.get("c2").map(c => c.range.to_a1()),
      Some("B2"),
      msg="case \{i}",
    )
    let got = cs.add(sheet="S", range=range("Z9"), text="w", at="t").id
    assert_eq(got, want, msg="case \{i}")
  }
}
