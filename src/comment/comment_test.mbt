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
      Insert(axis=Rows, at=0, count=2),
      [("c1", "B5:C7"), ("c2", "A1"), ("c3", "D6")],
      [],
    ),
    (
      "タスク",
      Delete(axis=Rows, at=3, count=1),
      [("c1", "B3:C4"), ("c2", "A1")],
      ["c3"],
    ),
    (
      "一覧",
      Delete(axis=Rows, at=0, count=1),
      [("c1", "B3:C5"), ("c3", "D4")],
      ["c2"],
    ),
    (
      "一覧",
      Insert(axis=Rows, at=5, count=1),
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
test "edit_lines: シートの名前は大文字小文字を区別しない" {
  let cs = @comment.Comments::new()
  let _ = cs.add(sheet="Sheet1", range=range("A2"), text="x", at="t1")
  let _ = cs.edit_lines("SHEET1", Insert(axis=Rows, at=0, count=1))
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
  let unsaved : Array[(String, @core.LineEdit)] = [
    ("タスク", Insert(axis=Rows, at=0, count=1)),
    ("一覧", Delete(axis=Rows, at=1, count=1)),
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
  let unsaved : Array[(String, @core.LineEdit)] = [
    ("タスク", Insert(axis=Cols, at=1, count=1)),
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
  let del : @core.LineEdit = Delete(axis=Rows, at=1, count=1)
  assert_eq(cs.edit_lines("S", del), ["c2"])
  // 画面と API には今の番地で、消えたコメントは出ない
  assert_eq(cs.get("c1").map(c => c.range.to_a1()), Some("B2:C2"))
  assert_eq(cs.get("c2"), None)
  let ranges = (j : Json) => {
    let back = @comment.Comments::parse(j.stringify())
    back.items.map(c => (c.id, c.range.to_a1()))
  }
  // ファイルには、ディスクの xlsx の番地で書く（起動し直すと元の広さで戻る）
  let unsaved : Array[(String, @core.LineEdit)] = [("S", del)]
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
test "on_sheet は、範囲が行の削除で消えて保存を待つコメントでも true" {
  let c = @comment.Comments::new()
  let _ = c.add(
    sheet="S",
    range=@core.Range::parse("A2").unwrap(),
    text="見て",
    at="2026-12-06T10:00:00+09:00",
  )
  assert_true(c.on_sheet("s"))
  assert_true(!c.on_sheet("T"))
  // 保存したコメントだけが、範囲が消えても保存までファイルに残る
  c.saved([][:])
  let removed = c.edit_lines("S", Delete(axis=Rows, at=1, count=1))
  assert_eq(removed.length(), 1)
  assert_true(c.on_sheet("S"))
}
