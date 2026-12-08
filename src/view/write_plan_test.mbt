///|
/// 書式の表。0 は標準、1 は日付（num_fmt 14）、2 は折り返し。
fn plan_styles() -> @core.StyleTable {
  let st = @core.Workbook::new().styles
  st.cell_formats.push(@core.CellFormat::new(num_fmt_id=14))
  st.cell_formats.push(@core.CellFormat::new(wrap=true))
  st
}

///|
fn plan_at(a : String) -> @core.CellRef {
  @core.CellRef::parse(a).unwrap()
}

///|
fn plan_cw(
  entry : @view.Entry,
  expect? : @view.Entry,
  style? : @view.StyleWrite,
  kind? : @view.FormulaKindWrite,
) -> @view.CellWrite {
  { at: plan_at("B2"), entry, expect, style, kind, }
}

///|
/// 今のセル。before は人から見た中身で、ここではセルの中身と同じにする。
fn plan_now(cell? : @core.Cell, merge? : String) -> @view.CellNow {
  {
    cell,
    before: @view.entry_of_cell(cell),
    merge: merge.map(m => @core.Range::parse(m).unwrap()),
  }
}

///|
/// 書く決めの、書式の部分だけを見る形。書かないなら Same か Skip の理由。
fn plan_summary(p : @view.CellPlan) -> String {
  match p {
    Same => "same"
    Skip({ why: Changed, .. }) => "skip changed"
    Skip({ why: StyleChanged(style_now~), .. }) => "skip style_now=\{style_now}"
    Skip({ why: Merged(merge~), .. }) => "skip merged \{merge.to_a1()}"
    Skip({ why: InArray(owner~), .. }) => "skip array \{owner.to_a1()}"
    Skip({ why: Rejected(message~), .. }) =>
      if message.has_prefix("num_fmt: ") {
        "skip num_fmt"
      } else {
        "skip \{message}"
      }
    Write({ style: Keep, .. }) => "write keep"
    Write({ style: To(id), .. }) => "write to \{id.value}"
    Write({ style: Patch(p), .. }) =>
      "write patch num_fmt=\{p.num_fmt is Some(_)} wrap=\{p.wrap is Some(true)}"
  }
}

///|
test "plan_write: 書くか、書かない理由と、書式の決め方" {
  let st = plan_styles()
  let num = (n : Double, style : Int32) => @core.Cell::new(Number(n), style~)
  let date : @view.StyleWrite = Typed(Builtin(14))
  let array = @core.Cell::new(Number(1.0), formula=@core.Formula::{
    text: "{1,2}",
    kind: @core.FormulaKind::Array(@core.Range::parse("B2:C2").unwrap()),
  })
  let cases : Array[(String, @view.CellWrite, @view.CellNow, Bool, String)] = [
    (
      "expect が今の中身と違う",
      plan_cw(Value(Number(2.0)), expect=Value(Number(9.0))),
      plan_now(cell=num(1.0, 0)),
      true,
      "skip changed",
    ),
    (
      "中身が同じ",
      plan_cw(Value(Number(1.0))),
      plan_now(cell=num(1.0, 0)),
      true,
      "same",
    ),
    (
      "中身が同じでも style_set が今の書式と違えば書く",
      plan_cw(Value(Number(1.0)), style=Set(2)),
      plan_now(cell=num(1.0, 0)),
      true,
      "write to 2",
    ),
    (
      "中身が同じで style_set も今の書式と同じ",
      plan_cw(Value(Number(1.0)), style=Set(2)),
      plan_now(cell=num(1.0, 2)),
      true,
      "same",
    ),
    (
      "中身が同じでも式の種類が違えば書く",
      plan_cw(Formula("A1"), kind=Normal),
      plan_now(
        cell=@core.Cell::new(
          Empty,
          formula=@core.Formula::spill("A1", plan_at("B2")),
        ),
      ),
      true,
      "write keep",
    ),
    (
      "結合の左上でないセルに値",
      plan_cw(Value(Number(2.0))),
      plan_now(merge="A1:C3"),
      true,
      "skip merged A1:C3",
    ),
    (
      "結合の左上でないセルを空にする",
      plan_cw(Value(Empty)),
      plan_now(cell=num(1.0, 0), merge="A1:C3"),
      true,
      "write keep",
    ),
    (
      "結合の左上には書ける",
      plan_cw(Value(Number(2.0))),
      plan_now(merge="B2:C3"),
      true,
      "write keep",
    ),
    (
      "配列数式の持ち主",
      plan_cw(Value(Number(2.0))),
      plan_now(cell=array),
      true,
      "skip array B2",
    ),
    (
      "打った形の形式は、標準のセルに当てる",
      plan_cw(Value(Number(46000.0)), style=date),
      plan_now(),
      true,
      "write patch num_fmt=true wrap=false",
    ),
    (
      "打った形の形式は、形式のあるセルには当てない",
      plan_cw(Value(Number(46000.0)), style=date),
      plan_now(cell=num(1.0, 1)),
      true,
      "write keep",
    ),
    (
      "書式を足せないブックでは形式を当てない",
      plan_cw(Value(Number(46000.0)), style=date),
      plan_now(),
      false,
      "write keep",
    ),
    (
      "表示の形式の番号が組み込みにも numFmts にも無い",
      plan_cw(Value(Number(1.0)), style=Typed(Builtin(200))),
      plan_now(),
      true,
      "skip num_fmt",
    ),
    (
      "読めない書式の文字",
      plan_cw(Value(Number(1.0)), style=Typed(Code("[Red"))),
      plan_now(),
      true,
      "skip num_fmt",
    ),
    (
      "書式を足せないブックでも、読めない形式は断る",
      plan_cw(Value(Number(1.0)), style=Typed(Builtin(200))),
      plan_now(),
      false,
      "skip num_fmt",
    ),
    (
      "打った形の形式と改行の折り返しは、1 つの差分にまとめる",
      plan_cw(Value(Text("a\nb")), style=Typed(Builtin(49))),
      plan_now(),
      true,
      "write patch num_fmt=true wrap=true",
    ),
    (
      "改行の無い文字には折り返しを当てない",
      plan_cw(Value(Text("ab"))),
      plan_now(),
      true,
      "write keep",
    ),
    (
      "元に戻す書式の style_expect が違えば、番号が表に無くても StyleChanged",
      plan_cw(Value(Number(2.0)), style=Restore(to=9, expect=2)),
      plan_now(cell=num(1.0, 0)),
      true,
      "skip style_now=0",
    ),
    (
      "元に戻す書式は、今の書式が style_expect なら戻す",
      plan_cw(Value(Number(2.0)), style=Restore(to=1, expect=0)),
      plan_now(cell=num(1.0, 0)),
      true,
      "write to 1",
    ),
    (
      "元に戻す書式は、今の書式が style_expect でなければ戻さない",
      plan_cw(Value(Number(2.0)), style=Restore(to=1, expect=2)),
      plan_now(cell=num(1.0, 0)),
      true,
      "skip style_now=0",
    ),
    (
      "元に戻す書式の番号が表に無い",
      plan_cw(Value(Number(2.0)), style=Restore(to=9, expect=0)),
      plan_now(cell=num(1.0, 0)),
      true,
      "skip style 9 が書式の表に無い",
    ),
    (
      "style_set の番号が表に無い",
      plan_cw(Value(Number(2.0)), style=Set(-1)),
      plan_now(),
      true,
      "skip style_set -1 が書式の表に無い",
    ),
    (
      "改行のある文字に折り返しを当てる",
      plan_cw(Value(Text("a\nb"))),
      plan_now(),
      true,
      "write patch num_fmt=false wrap=true",
    ),
    (
      "折り返しのあるセルには足さない",
      plan_cw(Value(Text("a\nb"))),
      plan_now(cell=num(1.0, 2)),
      true,
      "write keep",
    ),
    (
      "書式を戻す書き込みでは折り返しを当てない",
      plan_cw(Value(Text("a\nb")), style=Set(1)),
      plan_now(),
      true,
      "write to 1",
    ),
    (
      "書式を足せないブックでは折り返しを当てない",
      plan_cw(Value(Text("a\nb"))),
      plan_now(),
      false,
      "write keep",
    ),
  ]
  for c in cases {
    let got = @view.plan_write(c.1, c.2, st, can_add_formats=c.3)
    assert_eq(plan_summary(got), c.4, msg=c.0)
  }
}

///|
test "plan_write: 書くセルは、式の種類と xlsx のメモを残し、resolve は書式の表に差分の書式を足す" {
  let st = plan_styles()
  let memo : @core.Note = Memo({ author: "a", at: None, text: "メモ", })
  let noted = @core.Cell::new(Number(1.0)).with_note(Some(memo))
  let cases : Array[(String, @view.CellWrite, @core.Formula?)] = [
    ("値", plan_cw(Value(Number(2.0))), None),
    (
      "打った式はこぼれる式",
      plan_cw(Formula("A1")),
      Some(@core.Formula::spill("A1", plan_at("B2"))),
    ),
    (
      "Normal の式は普通の式",
      plan_cw(Formula("A1"), kind=Normal),
      Some(@core.Formula::normal("A1")),
    ),
  ]
  for c in cases {
    guard @view.plan_write(c.1, plan_now(cell=noted), st, can_add_formats=true)
      is Write(p) else {
      fail("書かなかった: \{c.0}")
    }
    let cell = p.cell(p.resolve_style(st))
    assert_eq((cell.formula, cell.note), (c.2, Some(memo)), msg=c.0)
  }
  // 改行の折り返しを足した書式は、表に足した折り返しの書式
  guard @view.plan_write(
      plan_cw(Value(Text("a\nb"))),
      plan_now(),
      st,
      can_add_formats=true,
    )
    is Write(p) else {
    fail("書かなかった")
  }
  let n = p.resolve_style(st)
  assert_true(st.wraps(n))
}
