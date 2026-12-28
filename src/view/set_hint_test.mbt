///|
/// 11 行目（A11:D11）を書式 above11 で、12 行目以降を cells（番地、書く前の書式）のとおりに書いたブックで、cells を書いた
/// ことにした hints の `range above` の並び。before_value の番地は、書く前に値があったことにする。
fn hints_of(
  above11 : (@core.Workbook) -> Int32,
  cells : Array[(String, Int32?)],
  before_value~ : Array[String] = [],
  extra~ : Array[String] = [],
) -> Array[String] {
  let wb = one_sheet([])
  let s = above11(wb)
  for c in ["A11", "B11", "C11", "D11"] {
    put(wb, c, Text("x"), s)
  }
  for at in extra {
    put(wb, at, Text("y"), 0)
  }
  let written = cells.map(c => {
    put(wb, c.0, Text("v"), 0)
    @view.Written::{
      at: @core.CellRef::parse(c.0).unwrap(),
      before: if before_value.contains(c.0) {
        Value(Text("old"))
      } else {
        Value(Empty)
      },
      after: Value(Text("v")),
      style_before: c.1,
      style_after: c.1.map(_ => 3),
      before_kind: None,
    }
  })
  @view.set_hints(wb, wb.sheet("S").unwrap(), written).map(h => {
    "\{h.range.to_a1()} \{h.above.to_a1()}"
  })
}

///|
test "set_hints: 上の行に書式があり、書いた行に書式が無ければ知らせる" {
  let side = Some(@core.BorderSide::{ style: Thin, color: None, })
  let border = (wb : @core.Workbook) => {
    bordered(wb, { ..@core.Border::none(), bottom: side, })
  }
  let patch = (p : @core.FormatPatch) => (wb : @core.Workbook) => styled(wb, p)
  let none = @core.FormatPatch::none()
  let row12 = [("A12", None), ("B12", None), ("C12", None), ("D12", None)]
  let cases : Array[(String, (@core.Workbook) -> Int32, Array[String])] = [
    ("罫線", border, ["A12:D12 A11:D11"]),
    (
      "塗り",
      patch({ ..none, fill: Some(SolidFill(Rgb(0xFFFFFF00))), }),
      ["A12:D12 A11:D11"],
    ),
    ("折り返し", patch({ ..none, wrap: Some(true), }), ["A12:D12 A11:D11"]),
    (
      "横の揃え",
      patch({ ..none, horizontal: Some(Center), }),
      ["A12:D12 A11:D11"],
    ),
    (
      "縦の揃え",
      patch({ ..none, vertical: Some(Top), }),
      ["A12:D12 A11:D11"],
    ),
    ("太字だけは知らせない", patch({ ..none, bold: Some(true), }), []),
    ("表示の形式だけは知らせない", patch(num_fmt("0.00")), []),
    ("書式の無い行の下", _ => 0, []),
  ]
  for c in cases {
    assert_eq(hints_of(c.1, row12), c.2, msg=c.0)
  }
  // 書いた列が飛ぶときは左端から右端
  assert_eq(hints_of(border, [("A12", None), ("C12", None)]), [
    "A12:C12 A11:C11",
  ])
  // 書く前に書式のあったセルがあれば、書き手が書式を決めたとみなす
  assert_eq(hints_of(border, [("A12", None), ("B12", Some(5))]), [])
  // 書いた後に書式が付いても、書く前に無ければ知らせる（30% や改行で set が書式を足す）
  assert_eq(hints_of(border, [("A12", Some(0)), ("B12", None)]), [
    "A12:B12 A11:B11",
  ])
  // 書いた列に前から値があれば、表の続きの新しい行ではない
  assert_eq(hints_of(border, row12, before_value=["B12"]), [])
  // 書いていない列に値があっても知らせる
  assert_eq(hints_of(border, [("A12", None)], extra=["F12"]), ["A12 A11"])
  // 上の行の書式が書いた列の外だけなら知らせない
  assert_eq(hints_of(border, [("F12", None)]), [])
  // 2 行を書いたら、上の行に書式のある行だけ
  assert_eq(hints_of(border, [("A12", None), ("A13", None)]), ["A12 A11"])
  // 1 行目は知らせない
  assert_eq(hints_of(border, [("A1", None)]), [])
  // 文
  let wb = one_sheet([])
  put(wb, "A11", Text("x"), border(wb))
  put(wb, "A12", Text("v"), 0)
  let hints = @view.set_hints(wb, wb.sheet("S").unwrap(), [
    {
      at: @core.CellRef::parse("A12").unwrap(),
      before: Value(Empty),
      after: Value(Text("v")),
      style_before: None,
      style_after: None,
      before_kind: None,
    },
  ])
  assert_eq(hints.map(h => h.text), [
    "A12 は書式が無く、すぐ上の A11 には書式（罫線、塗り、折り返し、揃え）がある。表の続きなら、書いた値を消してから insert-rows --sheet S 12 で上の行の書式を写して書き直し、check --rule doubled-bottom-border で閉じの線を確かめる",
  ])
}
