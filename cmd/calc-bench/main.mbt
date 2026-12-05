///|
/// 手元の計測。WBS に似た合成のブック（1,199 行 × 5 列で 5,995 個の式、うち 1,200 個は OFFSET で伸びる範囲を数える）を作り、
/// 全部の再計算と、1 セルを書いたときの再計算の時間をミリ秒で出す（monotonic_clock_end はマイクロ秒を返す）。
/// B601 は、600 行ぶんの OFFSET の式が数える範囲の中にあり、書くとその式を全部計算し直す。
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
  // 1 回だけの計測は数ミリ秒ぶれた（同じ書き込みが 0.07 ms と 2 ms）ので、値を変えて 200 回書き、中央値を出す
  let write = (col : Int32, base : Double) => {
    let times : Array[Double] = []
    let mut changed = 0
    for i in 0..<200 {
      let t = @bench.monotonic_clock_start()
      let r = calc
        .set_cell(
          "WBS",
          { row: 600, col, },
          @core.Cell::of_value(Number(base + (i % 2).to_double())),
        )
        .unwrap()
      times.push(@bench.monotonic_clock_end(t) / 1000.0)
      changed = r.changed.length()
    }
    times.sort()
    (times[times.length() / 2], times[times.length() - 1], changed)
  }
  let (one, one_max, one_changed) = write(2, 46100.0)
  let (plain, plain_max, plain_changed) = write(3, 46200.0)
  let (name, name_max, name_changed) = write(1, 0.0)
  println("式: \{rows - 1} 行 × 5 列")
  println("Calc::new: \{t_new} ms")
  println(
    "recalc_all: \{t_full} ms（変わったセル \{full.changed.length()}）",
  )
  println(
    "C601 を書く: 中央値 \{one} ms、最大 \{one_max} ms（変わったセル \{one_changed}）",
  )
  println(
    "D601 を書く: 中央値 \{plain} ms、最大 \{plain_max} ms（変わったセル \{plain_changed}）",
  )
  println(
    "B601 を書く（OFFSET の範囲の中）: 中央値 \{name} ms、最大 \{name_max} ms（変わったセル \{name_changed}）",
  )
}
