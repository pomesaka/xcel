///|
/// rows は 1 から数えた行。
fn row_order(
  sheet : String,
  range : String,
  rows : Array[Int32],
) -> @core.RowOrder {
  { sheet, range: range_(range), rows: rows.map(r => r - 1), }
}

///|
/// 並べ替えを確かめてから当てて保存し、(保存した部品, 開き直したブック, 当てたブック) を返す。
fn sorted_book(
  orders : Array[@core.RowOrder],
  parts? : Array[(String, String)],
) -> (Map[String, String], @xlsx.Book, @xlsx.Book) raise {
  let book = @xlsx.Book::open(@testbook.build(parts.unwrap_or(rows_parts())))
  let calc = @calc.Calc::new(book.workbook, today=0)
  for o in orders {
    book.check_sort(o)
    calc.sort_rows(o).unwrap() |> ignore
  }
  let out = book.save()
  (unzip(out), @xlsx.Book::open(out), book)
}

///|
test "並べ替えを保存すると、動いたセルと書き換えた式を書き、行の高さと規則と sortState は元のまま" {
  let sort_state = "<autoFilter ref=\"A1:C6\"><sortState ref=\"A2:C6\"><sortCondition descending=\"1\" ref=\"A2:A6\"/></sortState></autoFilter>"
  let parts = rows_parts()
  // ハイパーリンク A2 は範囲に掛かると断るので除く
  let s = part_of(parts, "xl/worksheets/sheet1.xml")
    .replace(old="<autoFilter ref=\"A1:C6\"/>", new=sort_state)
    .replace(
      old="<hyperlinks><hyperlink ref=\"A2\" location=\"T!A1\"/></hyperlinks>",
      new="",
    )
    .replace(
      old="<v>2</v></c></row>",
      new="<v>2</v></c><c r=\"C1\"><f>A2+0</f><v>2</v></c></row>",
    )
  let parts = @testbook.with_part(parts, "xl/worksheets/sheet1.xml", Some(s))
  // S!A1:C3 を 3、1、2 行目の順に。B は共有の式 A1*2 で、行と一緒に動いて自分の行の A を指す。
  // 綴りの変わる式は、C1 に足した A2 で見る
  let (out, reopened, book) = sorted_book(
    [row_order("S", "A1:C3", [3, 1, 2])],
    parts~,
  )
  let s = out.get("xl/worksheets/sheet1.xml").unwrap()
  // (含む文字, 含むか)
  let cases : Array[(String, Bool)] = [
    ("<c r=\"A1\"><v>3</v></c>", true),
    ("<c r=\"A2\"><v>1</v></c>", true),
    // 共有の式は、ずらした後も自分の行の A を指して綴りが変わらないので、元のまま書く
    (
      "<c r=\"B1\"><f t=\"shared\" ref=\"B1:B3\" si=\"0\">A1*2</f><v>6</v>", true,
    ),
    ("<c r=\"B2\"><f t=\"shared\" si=\"0\"/><v>2</v>", true),
    // C1 の A2+0 は 2 行目へ動き、1 行下を指す
    ("<c r=\"C2\"><f>A3+0</f><v>2</v></c>", true),
    // 範囲の外の式は書き換えない
    ("<c r=\"C5\"><f>SUM(A1:A3)</f>", true),
    ("<row r=\"6\" ht=\"30\" customHeight=\"1\">", true),
    ("<conditionalFormatting sqref=\"A1:A3\">", true),
    ("<formula1>$A$1:$A$3</formula1>", true),
    (sort_state, true),
  ]
  for c in cases {
    assert_eq(s.contains(c.0), c.1, msg=c.0)
  }
  // ほかのシートから範囲を指す式も書き換えない
  assert_true(
    out.get("xl/worksheets/sheet2.xml").unwrap().contains("<f>S!A3+1</f>"),
  )
  assert_eq(model_view(reopened.workbook), model_view(book.workbook))
}

///|
test "保存で書き戻せない部品のあるシートの並べ替えは、当てる前に断る" {
  // (部品, 並べ替え, 断るか)
  let cases : Array[(Array[(String, String)], @core.RowOrder, Bool)] = [
    // ハイパーリンク A2 に掛かる
    (rows_parts(), row_order("S", "A1:A3", [3, 2, 1]), true),
    // ハイパーリンクの外
    (rows_parts(), row_order("S", "B1:C3", [3, 2, 1]), false),
    // 関係（rId9）の無い、見つからない表とメモのあるシート。範囲に掛かるかを決められないので断る
    (
      rows_parts(
        s_after="<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>",
      ),
      row_order("S", "B1:C3", [3, 2, 1]),
      true,
    ),
    (
      rows_parts(s_after="<legacyDrawing r:id=\"rId9\"/>"),
      row_order("S", "B1:C3", [3, 2, 1]),
      true,
    ),
    // 表は並べないシート（T）にあれば断らない
    (
      rows_parts(
        t_after="<tableParts count=\"1\"><tablePart r:id=\"rId9\"/></tableParts>",
      ),
      row_order("S", "B1:C3", [3, 2, 1]),
      false,
    ),
  ]
  for i, c in cases {
    let book = @xlsx.Book::open(@testbook.build(c.0))
    let refused = (Ok(book.check_sort(c.1)) catch {
        @xlsx.XlsxError(_) => Err(())
      })
      is Err(_)
    assert_eq(refused, c.2, msg="case \{i}")
  }
}

///|
test "乱数の並べ替えを保存して読み直すと、今のモデルと同じ" {
  let mut state = 17
  let next = (n : Int32) => {
    state = (state * 1103515245 + 12345) & 0x7fffffff
    state % n
  }
  let mut applied = 0
  for seed in 0..<30 {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    if next(2) == 0 {
      calc.set_hidden("S", Rows, 1, 1, true).unwrap() |> ignore
    }
    for _ in 0..<3 {
      // ハイパーリンク（S!A2）と結合（S!A8:B9）を避けて、B 列から右、7 行目まで
      let sheet = if next(3) == 0 { "T" } else { "S" }
      let r0 = next(6)
      let r1 = r0 + next(7 - r0)
      let c0 = 1 + next(2)
      let rows = Array::makei(r1 - r0 + 1, i => r0 + i)
      for i = rows.length() - 1; i > 0; i = i - 1 {
        let j = next(i + 1)
        let t = rows[i]
        rows[i] = rows[j]
        rows[j] = t
      }
      let o : @core.RowOrder = {
        sheet,
        range: {
          start: { row: r0, col: c0, },
          end: { row: r1, col: c0 + next(2), },
        },
        rows,
      }
      let ok = (Ok(book.check_sort(o)) catch { _ => Err(()) }) is Ok(_) &&
        calc.sort_rows(o) is Ok(_)
      if ok {
        applied += 1
      }
    }
    let reopened = @xlsx.Book::open(book.save())
    assert_eq(
      model_view(reopened.workbook),
      model_view(book.workbook),
      msg="seed=\{seed}",
    )
  }
  assert_true(applied >= 80, msg="applied=\{applied}")
}

///|
test "並べ替えは、ハイパーリンクを前の行の編集でずれた位置で比べる" {
  // ハイパーリンクは開いたときに A2（rows_parts）。上に 10 行足すと A12
  // (名前, 並べ替え, 断る文に含む文字（None なら通す）)
  let cases : Array[(String, @core.RowOrder, String?)] = [
    (
      "ずれた位置のハイパーリンクに掛かる並べ替え",
      row_order("S", "A12:A13", [2, 1]),
      Some("a hyperlink at A12 would not move with the sorted cells"),
    ),
    (
      "開いたときの位置だけに掛かる並べ替え",
      row_order("S", "A2:A3", [2, 1]),
      None,
    ),
  ]
  let failed : Array[String] = []
  for c in cases {
    let book = @xlsx.Book::open(@testbook.build(rows_parts()))
    let calc = @calc.Calc::new(book.workbook, today=0)
    let e : @core.LineEdit = Insert(axis=Rows, at=0, count=10, across=Whole)
    book.check_line_edit("S", e)
    calc.edit_lines("S", e).unwrap() |> ignore
    let got = try book.check_sort(c.1) catch {
      err => Some("\{err}")
    } noraise {
      _ => None
    }
    let ok = match (c.2, got) {
      (None, None) => true
      (Some(want), Some(g)) => g.contains(want)
      _ => false
    }
    if !ok {
      failed.push("\{c.0}: \{got.unwrap_or("通った")}")
    }
  }
  assert_eq(failed, [])
}
