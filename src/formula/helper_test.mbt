///|
/// テスト用のシート。既定は Sheet1 と Sheet2 だけがあり（sheet_names で並びを変えられる）、cells に書いたセルだけが値を持つ。
fn env_of(
  cells : Array[(String, @core.Value)],
  at~ : String = "Z100",
  today~ : Int32 = 46000,
  date_system~ : @core.DateSystem = Date1900,
  formats~ : Array[(String, String)] = [],
  names~ : Array[(String, String)] = [],
  sheet2_rows~ : Int32 = 100,
  spills~ : Array[(String, String)] = [],
  hidden_rows~ : Array[Int32] = [],
  filtered_rows~ : Array[Int32] = [],
  formulas~ : Array[(String, String)] = [],
  phonetics~ : Array[(String, String)] = [],
  sheet_names~ : Array[String] = ["Sheet1", "Sheet2"],
  tables~ : Array[@core.SheetTable] = [],
) -> @formula.Env {
  let m : Map[String, @core.Value] = Map([])
  for c in cells {
    let (k, v) = c
    let key = if k.contains("!") { k } else { "Sheet1!" + k }
    m[key] = v
  }
  let fm : Map[String, String] = Map([])
  for f in formats {
    fm["Sheet1!" + f.0] = f.1
  }
  // こぼれる式の持ち主（"A1" か "Sheet2!A1"）から、こぼした範囲（"A1:B3"）
  let sp : Map[String, String] = Map([])
  for x in spills {
    sp[if x.0.contains("!") { x.0 } else { "Sheet1!" + x.0 }] = x.1
  }
  let nm : Map[String, String] = Map([])
  // Env の決めどおり、名前は大文字小文字を区別せずに引く
  for n in names {
    nm[n.0.to_upper()] = n.1
  }
  {
    sheet: "Sheet1",
    cell: @core.CellRef::parse(at).unwrap(),
    today,
    now: today.to_double() + 0.75,
    date_system,
    get_cell: (s, c) => m.get(s + "!" + c.to_a1()).unwrap_or(Empty),
    sheet_extent: s => {
      if s == "Sheet1" {
        Some({ rows: 100, cols: 30, })
      } else if s == "Sheet2" {
        Some({ rows: sheet2_rows, cols: 30, })
      } else if sheet_names.contains(s) {
        Some({ rows: 100, cols: 30, })
      } else {
        None
      }
    },
    number_format: (s, c) => {
      @core.NumFmt::parse(fm.get(s + "!" + c.to_a1()).unwrap_or("General"))
    },
    external: _ => None,
    defined_name: (_, n) => {
      match nm.get(n.to_upper()) {
        Some(f) => Some(@formula.parse(f) catch { _ => panic() })
        None => None
      }
    },
    dynamic_ref: (_, _) => (),
    spill_range: (s, c) => {
      sp.get(s + "!" + c.to_a1()).map(r => @core.Range::parse(r).unwrap())
    },
    // hidden_rows と filtered_rows は Sheet1 の 1 から数えた行の番号
    row_visibility: (s, r) => {
      if s != "Sheet1" {
        Shown
      } else if hidden_rows.contains(r + 1) {
        Hidden
      } else if filtered_rows.contains(r + 1) {
        Filtered
      } else {
        Shown
      }
    },
    // formulas は ("A1" か "Sheet2!A1", 式)。値は cells に別に書く
    cell_formula: (s, c) => {
      for f in formulas {
        let key = if f.0.contains("!") { f.0 } else { "Sheet1!" + f.0 }
        if key == s + "!" + c.to_a1() {
          return Some(@formula.parse(f.1) catch { _ => panic() })
        }
      }
      None
    },
    cell_phonetic: (s, c) => {
      for p in phonetics {
        let key = if p.0.contains("!") { p.0 } else { "Sheet1!" + p.0 }
        if key == s + "!" + c.to_a1() {
          return Some(p.1)
        }
      }
      None
    },
    sheet_names: () => sheet_names,
    table: (name, here) => {
      for st in tables {
        let hit = match name {
          Some(n) => st.table.name.to_lower() == n.to_lower()
          None =>
            st.sheet == "Sheet1" &&
            st.table.range.overlaps({ start: here, end: here, })
        }
        if hit {
          return Some(st)
        }
      }
      None
    },
    column_index: None,
  }
}

///|
fn ev(formula : String, env : @formula.Env) -> @core.Value raise {
  @formula.eval_value(@formula.parse(formula), env)
}

///|
fn n(x : Double) -> @core.Value {
  Number(x)
}

///|
fn t(s : String) -> @core.Value {
  Text(s)
}

///|
fn b(x : Bool) -> @core.Value {
  Bool(x)
}

///|
fn err(e : @core.ErrorValue) -> @core.Value {
  Error(e)
}

///|
/// (式, 期待の値) の表を、同じ env で評価して照らす。
fn check_table(
  cases : Array[(String, @core.Value)],
  env : @formula.Env,
) -> Unit raise {
  for c in cases {
    let (f, want) = c
    let got = ev(f, env)
    if got != want {
      fail("\{f}: got \{debug_string(got)}, want \{debug_string(want)}")
    }
  }
}

///|
fn debug_string(v : @core.Value) -> String {
  match v {
    Empty => "Empty"
    Number(x) => "Number(\{x})"
    Text(s) => "Text(\{s})"
    Bool(x) => "Bool(\{x})"
    Error(e) => "Error(\{e.to_excel()})"
  }
}
