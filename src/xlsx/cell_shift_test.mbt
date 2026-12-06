///|
fn cells_edit(range : String, dir : @core.CellShift) -> @core.LineEdit {
  @core.LineEdit::cells(@core.Range::parse(range).unwrap(), dir)
}

///|
fn shift_label(e : @core.LineEdit) -> String {
  let (kind, axis, at, count, across) = match e {
    Insert(axis~, at~, count~, across~) => ("ins", axis, at, count, across)
    Delete(axis~, at~, count~, across~) => ("del", axis, at, count, across)
  }
  let band = match across {
    Whole => "whole"
    Band(first~, last~) => "\{first}..\{last}"
  }
  "\{kind} \{axis is Rows} \{at} \{count} \{band}"
}

///|
test "セルの挿入と削除を保存すると、読み直したモデルが今のモデルと同じで、帯の外の行の文字は元のまま" {
  // (編集, 含む文字)
  let cases : Array[(@core.LineEdit, Array[String])] = [
    // 行の帯 A:B の 7 行目から下へ。結合 A8:B9 は帯にすっぽり入って動く。高さを持つ行 6 は元の文字のまま
    (
      cells_edit("A7:B7", Down),
      [
        "<row r=\"6\" ht=\"30\" customHeight=\"1\"><c r=\"A6\" s=\"1\"><v>6</v></c></row>",
        "<mergeCell ref=\"A9:B10\"/>", "<c r=\"A9\"><v>8</v></c>",
      ],
    ),
    // 列の帯 8..9 行目を右へ
    (
      cells_edit("A8:A9", Right),
      ["<mergeCell ref=\"B8:C9\"/>", "<c r=\"B8\"><v>8</v></c>"],
    ),
    (cells_edit("A7:B7", Up), ["<c r=\"A7\"><v>8</v></c>"]),
  ]
  for c in cases {
    let (out, reopened, book) = row_edited([("S", c.0)])
    let s = out.get("xl/worksheets/sheet1.xml").unwrap()
    for want in c.1 {
      assert_true(s.contains(want), msg=want)
    }
    assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  }
}

///|
test "セルの無い帯の編集は、元と同じバイト列で保存する" {
  let bytes = @testbook.build(rows_parts())
  let book = @xlsx.Book::open(bytes)
  @calc.Calc::new(book.workbook, today=0)
  .edit_lines("S", cells_edit("D1:D2", Down))
  .unwrap()
  |> ignore
  assert_eq(book.save(), bytes)
}

///|
test "共有の式の組の一部だけが帯で動いても、開き直すと同じ式" {
  let sheet = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f t=\"shared\" ref=\"A1:A3\" si=\"0\">B1*2</f><v>0</v></c><c r=\"B1\"><v>1</v></c></row>" +
    "<row r=\"2\"><c r=\"A2\"><f t=\"shared\" si=\"0\"/><v>0</v></c><c r=\"B2\"><v>2</v></c></row>" +
    "<row r=\"3\"><c r=\"A3\"><f t=\"shared\" si=\"0\"/><v>0</v></c><c r=\"B3\"><v>3</v></c></row>",
  )
  let parts = @testbook.with_part(
    @testbook.minimal_parts(),
    "xl/worksheets/sheet1.xml",
    Some(sheet),
  )
  for
    e in [
      cells_edit("A2", Down),
      cells_edit("A2", Up),
      cells_edit("A1", Down),
      cells_edit("A2:A3", Right),
    ] {
    let (_, reopened, book) = row_edited([("S", e)], parts~)
    assert_eq(
      model_view(reopened.workbook),
      model_view(book.workbook),
      msg=shift_label(e),
    )
  }
}

///|
test "表、メモ、図の下のセルを動かす帯の編集は、編集の前の確かめと保存で断り、動かさないなら通す" {
  // 表 A2:B5、メモ C3、図 E2:G5 と A7
  let cases : Array[(@core.LineEdit, Bool)] = [
    (cells_edit("A3", Down), true),
    (cells_edit("C3", Down), true),
    (cells_edit("C1:C2", Up), true),
    (cells_edit("E1", Down), true),
    (cells_edit("C2:C6", Right), true),
    (cells_edit("D1", Down), false),
    (cells_edit("A8", Down), false),
    (cells_edit("C5", Up), false),
    (cells_edit("H1", Right), false),
  ]
  for i, c in cases {
    let refused = placed_edited(placed_parts(), [c.0]) is Err(_)
    assert_eq(refused, c.1, msg="case \{i}")
  }
}

///|
test "乱数の行と列の編集とセルの挿入と削除を、確かめて当てて保存すると、読み直したモデルと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-cell-shift-roundtrip-3")
  let mut bands = 0
  for i in 0..<80 {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let done = []
    for _ in 0..<(1 + rng.int(limit=4)) {
      let at = rng.int(limit=10)
      let count = 1 + rng.int(limit=2)
      let first = rng.int(limit=6)
      let across : @core.Across = if rng.int(limit=3) == 0 {
        Whole
      } else {
        Band(first~, last=first + rng.int(limit=3))
      }
      let axis : @core.Axis = if rng.boolean() { Rows } else { Cols }
      let e : @core.LineEdit = if rng.boolean() {
        Insert(axis~, at~, count~, across~)
      } else {
        Delete(axis~, at~, count~, across~)
      }
      let ok = (Ok(book.check_line_edit("S", e)) catch { _ => Err(()) })
        is Ok(_)
      if ok && calc.edit_lines("S", e) is Ok(_) {
        done.push(shift_label(e))
        if across is Band(..) {
          bands += 1
        }
      }
    }
    let frozen = book.workbook.sheet("S").unwrap().freeze()
    match (Ok(book.save()) catch { e => Err(e) }) {
      Ok(out) =>
        assert_eq(
          model_view(@xlsx.Book::open(out).workbook),
          model_view(book.workbook),
          msg="\{i} \{done.join(",")}",
        )
      // 固定した行を全部消した編集だけは、保存を断る
      Err(_) => assert_true(frozen is None, msg="\{i} \{done.join(",")}")
    }
  }
  assert_true(bands > 40, msg="bands=\{bands}")
}
