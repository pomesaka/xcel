///|
fn range_move(
  from_sheet : String,
  from : String,
  to_sheet : String,
  to : String,
) -> @core.RangeMove {
  { from_sheet, from: range_(from), to_sheet, to: ref_(to), }
}

///|
/// 範囲の移動を確かめてから当てて保存し、(保存した部品, 開き直したブック, 当てたブック) を返す。
fn moved_book(
  moves : Array[@core.RangeMove],
) -> (Map[String, String], @xlsx.Book, @xlsx.Book) raise {
  let book = @xlsx.Book::open(@testbook.build(rows_parts()))
  let calc = @calc.Calc::new(book.workbook, today=0)
  for m in moves {
    book.check_move(m)
    calc.move_range(m).unwrap() |> ignore
  }
  let out = book.save()
  (unzip(out), @xlsx.Book::open(out), book)
}

///|
test "範囲の移動を保存すると、動いたセル、書き換えた式、規則、名前を書き、読み直すと今のモデルと同じ" {
  // S!A3 を S!E3 へ: 名前 top、T!A1、SUM(A1:A3) の端、共有の式の B3、入力規則の式、条件付き書式の範囲が変わる
  let (out, reopened, book) = moved_book([range_move("S", "A3", "S", "E3")])
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  // (含む文字, 含むか)
  let cases : Array[(String, Bool)] = [
    ("<c r=\"A3\">", false),
    ("<c r=\"E3\"><v>3</v></c>", true),
    ("<c r=\"B3\"><f>E3*2</f>", true),
    ("<c r=\"C5\"><f>SUM(A1:E3)</f>", true),
    ("<formula1>$A$1:$E$3</formula1>", true),
    ("<conditionalFormatting sqref=\"A1:A2\">", true),
    ("<conditionalFormatting sqref=\"E3\">", true),
    // 動かない部品はそのまま
    ("<hyperlink ref=\"A2\" location=\"T!A1\"/>", true),
    ("<mergeCell ref=\"A8:B9\"/>", true),
  ]
  for c in cases {
    assert_eq(s.contains(c.0), c.1, msg=c.0)
  }
  assert_true(
    out.get("xl/worksheets/sheet2.xml").unwrap().contains("<f>S!E3+1</f>"),
  )
  assert_true(
    out
    .get("xl/workbook.xml")
    .unwrap()
    .contains("<definedName name=\"top\">S!$E$3</definedName>"),
  )
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
  // 別のシートへ: 動いた式は元のシートを指したまま
  let (out, reopened, book) = moved_book([range_move("S", "C5", "T", "D1")])
  assert_true(
    out
    .get("xl/worksheets/sheet2.xml")
    .unwrap()
    .contains("<c r=\"D1\"><f>SUM(S!A1:A3)</f>"),
  )
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "保存で書き戻せない部品に掛かる範囲の移動は、当てる前に断る" {
  let with_part = (name : String, text : String) => {
    @testbook.with_part(rows_parts(), name, Some(text))
  }
  // (部品, 移動, 断るか)
  let cases : Array[(Array[(String, String)], @core.RangeMove, Bool)] = [
    // ハイパーリンク A2 に掛かる元か先
    (rows_parts(), range_move("S", "A2", "S", "F1"), true),
    (rows_parts(), range_move("S", "F1", "S", "A2"), true),
    (rows_parts(), range_move("S", "A3", "S", "E3"), false),
    // グラフが元のシートを指す
    (
      with_part("xl/charts/chart1.xml", "<c:f>S!$A$1:$A$3</c:f>"),
      range_move("S", "A3", "S", "E3"),
      true,
    ),
    // 関係（rId9）の無い、見つからない表とメモのあるシート。範囲に掛かるかを決められないので断る
    (
      rows_parts(
        t_after="<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>",
      ),
      range_move("S", "A3", "T", "E3"),
      true,
    ),
    (
      rows_parts(s_after="<legacyDrawing r:id=\"rId9\"/>"),
      range_move("S", "A3", "S", "E3"),
      true,
    ),
    // 表は動かさないシート（T）にあれば断らない
    (
      rows_parts(
        t_after="<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>",
      ),
      range_move("S", "A3", "S", "E3"),
      false,
    ),
  ]
  for i, c in cases {
    let book = @xlsx.Book::open(@testbook.build(c.0))
    let refused = (Ok(book.check_move(c.1)) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.2, msg="case \{i}")
  }
}

///|
test "乱数の範囲の移動を保存して読み直すと、今のモデルと同じ" {
  let mut state = 11
  let next = (n : Int32) => {
    state = (state * 1103515245 + 12345) & 0x7fffffff
    state % n
  }
  let sheet = () => if next(3) == 0 { "T" } else { "S" }
  let mut applied = 0
  for seed in 0..<30 {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let done = []
    for _ in 0..<3 {
      // ハイパーリンク（S!A2）と結合（S!A8:B9）を避けて、C 列から右で動かす
      let r0 = next(8)
      let c0 = 2 + next(3)
      let m : @core.RangeMove = {
        from_sheet: sheet(),
        from: {
          start: { row: r0, col: c0, },
          end: { row: r0 + next(3), col: c0 + next(2), },
        },
        to_sheet: sheet(),
        to: { row: next(10), col: 2 + next(5), },
      }
      let ok = (Ok(book.check_move(m)) catch { _ => Err(()) }) is Ok(_) &&
        calc.move_range(m) is Ok(_)
      if ok {
        applied += 1
        done.push(
          "\{m.from_sheet}!\{m.from.to_a1()}→\{m.to_sheet}!\{m.to.to_a1()}",
        )
      }
    }
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      model_view(reopened.workbook),
      model_view(book.workbook),
      msg="seed=\{seed} \{done.join(" ")}",
    )
  }
  // 断られた移動ばかりで、保存を確かめていないことにならないよう
  assert_true(applied >= 45, msg="applied=\{applied}")
}

///|
test "移動の後の行の編集が、保存の当て直しで断られるなら、入口で断る" {
  let t = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"A1\"><f>S!A3+1</f><v>4</v></c><c r=\"B1\"><v>5</v></c></row>" +
    "<row r=\"5\"><c r=\"A5\"><f t=\"array\" ref=\"A5:A6\">B1*1</f><v>5</v></c></row>" +
    "<row r=\"6\"><c r=\"A6\"><v>5</v></c></row>",
  )
  let parts = @testbook.with_part(
    rows_parts(),
    "xl/worksheets/sheet2.xml",
    Some(t),
  )
  // (行の編集, 断るか)。配列数式 A5:A6 は D10 へ動いたが、保存は開いたときの位置に行の編集を当て直す
  let cases : Array[(@core.LineEdit, Bool)] = [
    (Insert(axis=Rows, at=5, count=1), true),
    (Insert(axis=Rows, at=0, count=1), false),
  ]
  for i, c in cases {
    let book = @xlsx.Book::open(@testbook.build(parts))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let m = range_move("T", "A5:A6", "T", "D10")
    book.check_move(m)
    calc.move_range(m).unwrap() |> ignore
    let refused = (Ok(book.check_line_edit("T", c.0)) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.1, msg="case \{i}")
    if !refused {
      calc.edit_lines("T", c.0).unwrap() |> ignore
      let reopened = @xlsx.Book::open(book.save())
      assert_eq(model_view(reopened.workbook), model_view(book.workbook))
    }
  }
}

///|
test "解釈しない種類の条件付き書式が掛かる範囲の移動は、当てる前に断る" {
  let t = @testbook.sheet_xml(
    "<row r=\"1\"><c r=\"B1\"><v>5</v></c></row><row r=\"2\"><c r=\"B2\"><v>6</v></c></row>",
    after="<conditionalFormatting sqref=\"B1:B4\"><cfRule type=\"colorScale\" priority=\"2\"><colorScale><cfvo type=\"min\"/><cfvo type=\"max\"/><color rgb=\"FFF8696B\"/><color rgb=\"FF63BE7B\"/></colorScale></cfRule></conditionalFormatting>",
  )
  let parts = @testbook.with_part(
    rows_parts(),
    "xl/worksheets/sheet2.xml",
    Some(t),
  )
  // (移動, 断るか)
  let cases : Array[(@core.RangeMove, Bool)] = [
    (range_move("T", "B1:B2", "T", "E1"), true),
    (range_move("T", "B1:B2", "S", "E1"), true),
    (range_move("T", "C1", "T", "E1"), false),
  ]
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(parts))
    let refused = (Ok(book.check_move(c.0)) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.1, msg="\{c.0.to_sheet}!\{c.0.from.to_a1()}")
  }
}
