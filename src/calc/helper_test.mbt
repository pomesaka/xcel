///|
/// テストのセル。式のセルは、計算する前の保存された値（old）を持つ。
enum Spec {
  V(@core.Value)
  F(String, @core.Value)
}

///|
/// シート（既定は Sheet1 と Sheet2）のブックを作る。キーは `Sheet2!A1` か、シート名を省いた `A1`（Sheet1）。
fn book_of(
  cells : Array[(String, Spec)],
  names~ : Array[(String, Int32?, String)] = [],
  sheets~ : Array[String] = ["Sheet1", "Sheet2"],
) -> @core.Workbook {
  let book = @core.Workbook::new()
  for s in sheets {
    book.add_sheet(@core.Sheet::new(s)).unwrap() |> ignore
  }
  for c in cells {
    let k = key(c.0)
    let cell : @core.Cell = match c.1 {
      V(v) => @core.Cell::of_value(v)
      F(f, old) =>
        { value: old, formula: Some(@core.Formula::normal(f)), style: 0, }
    }
    book.sheet(k.sheet).unwrap().set(k.at, cell).unwrap()
  }
  for n in names {
    book
    .add_defined_name({
      name: n.0,
      local_sheet: n.1,
      formula: n.2,
      hidden: false,
    })
    .unwrap()
  }
  book
}

///|
fn key(s : String) -> @calc.CellKey {
  let (sheet, a1) = match s.split("!").map(p => p.to_owned()).collect() {
    [sh, a] => (sh, a)
    _ => ("Sheet1", s)
  }
  { sheet, at: @core.CellRef::parse(a1).unwrap(), }
}

///|
fn keys(ss : Array[String]) -> Array[@calc.CellKey] {
  ss.map(key)
}

///|
fn value(book : @core.Workbook, s : String) -> @core.Value {
  let k = key(s)
  match book.sheet(k.sheet).unwrap().get(k.at) {
    Some(c) => c.value
    None => Empty
  }
}

///|
fn n(x : Double) -> @core.Value {
  Number(x)
}

///|
fn set_value(calc : @calc.Calc, s : String, v : @core.Value) -> @calc.Report {
  let k = key(s)
  calc.set_cell(k.sheet, k.at, @core.Cell::of_value(v)).unwrap()
}

///|
fn set_formula(calc : @calc.Calc, s : String, f : String) -> @calc.Report {
  let k = key(s)
  calc
  .set_cell(k.sheet, k.at, {
    value: Empty,
    formula: Some(@core.Formula::normal(f)),
    style: 0,
  })
  .unwrap()
}
