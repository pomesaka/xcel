///|
/// 手元の計測。WBS に似た合成のブック（1,199 行 × 5 列で 5,995 個の式、うち 1,200 個は OFFSET で伸びる範囲を数える）を作り、
/// 全部の再計算と、1 セルを書いたときの再計算の時間をミリ秒で出す（monotonic_clock_end はマイクロ秒を返す）。
/// `moon run cmd/calc-bench --target native --release` で動かす。
fn main {
  let rows = 1200
  let book = @core.Workbook::new()
  let sheet = @core.Sheet::new("WBS")
  book.add_sheet(sheet).unwrap() |> ignore
  let put = (r : Int32, c : Int32, cell : @core.Cell) => {
    sheet.set({ row: r, col: c, }, cell).unwrap()
  }
  let f = (text : String) => @core.Cell::{
    value: Empty,
    formula: Some(@core.Formula::normal(text)),
    style: 0,
  }
  // 祝日の一覧（J1:J20）
  for i in 0..<20 {
    put(i, 9, @core.Cell::of_value(Number((46023 + i * 17).to_double())))
  }
  for r in 1..<rows {
    let n = (r + 1).to_string()
    put(r, 0, @core.Cell::of_value(Number(r.to_double())))
    put(r, 1, @core.Cell::of_value(Text("task \{r}")))
    put(r, 2, @core.Cell::of_value(Number((46023 + r % 300).to_double())))
    put(r, 3, @core.Cell::of_value(Number((46030 + r % 300).to_double())))
    put(r, 4, f("NETWORKDAYS(C\{n},D\{n},$J$1:$J$20)"))
    put(r, 5, f("IF(B\{n}=\"\",\"\",COUNTA(OFFSET($B$2,0,0,ROW()-1,1)))"))
    put(r, 6, f("EOMONTH(C\{n},0)"))
    put(r, 7, f("TEXTJOIN(\",\",TRUE,A\{n},B\{n})"))
    put(r, 8, f("IF(OR(WEEKDAY(C\{n},2)>5,COUNTIF($J$1:$J$20,C\{n})>0),1,0)"))
  }
  let t0 = @bench.monotonic_clock_start()
  let calc = @calc.Calc::new(book, today=46027)
  let t_new = @bench.monotonic_clock_end(t0) / 1000.0
  let t1 = @bench.monotonic_clock_start()
  let full = calc.recalc_all()
  let t_full = @bench.monotonic_clock_end(t1) / 1000.0
  let t2 = @bench.monotonic_clock_start()
  let one = calc
    .set_cell(
      "WBS",
      { row: 600, col: 2, },
      @core.Cell::of_value(Number(46100.0)),
    )
    .unwrap()
  let t_one = @bench.monotonic_clock_end(t2) / 1000.0
  let t3 = @bench.monotonic_clock_start()
  let plain = calc
    .set_cell(
      "WBS",
      { row: 600, col: 3, },
      @core.Cell::of_value(Number(46200.0)),
    )
    .unwrap()
  let t_plain = @bench.monotonic_clock_end(t3) / 1000.0
  println("式: \{rows - 1} 行 × 5 列")
  println("Calc::new: \{t_new} ms")
  println(
    "recalc_all: \{t_full} ms（変わったセル \{full.changed.length()}）",
  )
  println(
    "C601 を書く: \{t_one} ms（変わったセル \{one.changed.length()}）",
  )
  println(
    "D601 を書く: \{t_plain} ms（変わったセル \{plain.changed.length()}）",
  )
}
