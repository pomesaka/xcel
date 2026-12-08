///|
/// 行の中のセルが、書式の帯の決まり（RowCells の説明の 1〜3）を守っているか。破っていれば、どの行のどれかを返す。
fn check_runs(sheet : Sheet) -> String? {
  for row, data in sheet.rows {
    if check_row(data.cells) is Some(e) {
      return Some("行 \{row}: \{e}")
    }
  }
  None
}

///|
fn check_row(cs : RowCells) -> String? {
  let n = cs.run_first.length()
  if cs.run_last.length() != n || cs.run_style.length() != n {
    return Some("帯の 3 つの並びの長さが違う")
  }
  if cs.cols.length() != cs.cells.length() {
    return Some("中身のセルの 2 つの並びの長さが違う")
  }
  for i in 0..<cs.cols.length() {
    if i > 0 && cs.cols[i - 1] >= cs.cols[i] {
      return Some("中身のセルが列の昇順でない")
    }
    // 決まり 3: 中身のセルの並びに書式だけのセルを入れない
    if cs.cells[i].is_style_only() {
      return Some(
        "列 \{cs.cols[i]} の書式だけのセルが帯の外にある",
      )
    }
  }
  for j in 0..<n {
    if cs.run_first[j] > cs.run_last[j] {
      return Some("帯 \{j} の始めが終わりより右")
    }
    if j > 0 {
      // 決まり 2: 帯は列の昇順で重ならず、隣り合う同じ書式の帯はつなぐ
      if cs.run_last[j - 1] >= cs.run_first[j] {
        return Some("帯 \{j - 1} と \{j} が重なるか、昇順でない")
      }
      if cs.run_last[j - 1] + 1 == cs.run_first[j] &&
        cs.run_style[j - 1] == cs.run_style[j] {
        return Some("帯 \{j - 1} と \{j} が同じ書式で隣り合う")
      }
    }
  }
  // 決まり 1: 中身のセルの列は、どの帯にも入らない
  for col in cs.cols {
    if cs.run_at(col) is Some(j) {
      return Some("列 \{col} が中身のセルと帯 \{j} の両方にある")
    }
  }
  None
}

///|
test "check_runs は決まり 1〜3 を破った行を見つける" {
  let blank = Cell::new(Empty, style=1)
  let num = Cell::new(Number(1.0), style=1)
  // (破り方, 行)
  let cases : Array[(String, RowCells)] = [
    (
      "中身と帯の両方",
      {
        cols: [2],
        cells: [num],
        run_first: [1],
        run_last: [3],
        run_style: [1],
      },
    ),
    (
      "重なる帯",
      {
        cols: [],
        cells: [],
        run_first: [1, 3],
        run_last: [4, 5],
        run_style: [1, 2],
      },
    ),
    (
      "つないでいない帯",
      {
        cols: [],
        cells: [],
        run_first: [1, 4],
        run_last: [3, 5],
        run_style: [1, 1],
      },
    ),
    (
      "帯の外の書式だけのセル",
      { cols: [2], cells: [blank], run_first: [], run_last: [], run_style: [], },
    ),
  ]
  for c in cases {
    assert_true(check_row(c.1) is Some(_), msg=c.0)
  }
  let ok : RowCells = {
    cols: [0, 5],
    cells: [num, num],
    run_first: [1, 4],
    run_last: [3, 4],
    run_style: [1, 2],
  }
  assert_eq(check_row(ok), None)
}

///|
/// テストの中の乱数（線形合同法）。
priv struct Rand {
  mut seed : UInt64
}

///|
fn Rand::int(self : Rand, n : Int32) -> Int32 {
  self.seed = self.seed * 6364136223846793005UL + 1442695040888963407UL
  ((self.seed >> 33).to_int() & 0x7fffffff) % n
}

///|
/// セルを番地から引く素朴な表。シートと同じに見えるはずのもの。
priv struct Naive {
  cells : Map[CellRef, Cell]
}

///|
fn Naive::sorted(self : Naive) -> Array[(CellRef, Cell)] {
  let out = self.cells.iter().collect()
  out.sort_by((a, b) => Compare::compare(a.0, b.0))
  out
}

///|
let rows_n : Int32 = 10

///|
let cols_n : Int32 = 12

///|
fn same_as_naive(sheet : Sheet, naive : Naive, step : String) -> Unit raise {
  if check_runs(sheet) is Some(e) {
    fail("\{step}: \{e}")
  }
  let expected = naive.sorted()
  assert_eq(sheet.cells().collect(), expected, msg=step)
  assert_eq(sheet.cell_count(), expected.length(), msg=step)
  assert_eq(
    sheet.content_cells().collect(),
    expected.filter(p => !p.1.is_style_only()),
    msg=step,
  )
  for row in 0..<(rows_n + 4) {
    for col in 0..<(cols_n + 4) {
      let at : CellRef = { row, col, }
      assert_eq(sheet.get(at), naive.cells.get(at), msg="\{step} \{at.to_a1()}")
    }
  }
  let r : Range = { start: { row: 1, col: 2, }, end: { row: 6, col: 8, }, }
  assert_eq(
    sheet.cells_within(r),
    expected.filter(p => {
      p.0.row >= 1 && p.0.row <= 6 && p.0.col >= 2 && p.0.col <= 8
    }),
    msg=step,
  )
  // 書式の帯は、範囲の中で書式だけのセルが同じ書式で続く所を、範囲の幅で切ったもの
  let runs : Array[StyleRun] = []
  for p in expected {
    let (at, c) = p
    if !c.is_style_only() ||
      at.row < r.start.row ||
      at.row > r.end.row ||
      at.col < r.start.col ||
      at.col > r.end.col {
      continue
    }
    match runs.last() {
      Some(last) if last.row == at.row &&
        last.last + 1 == at.col &&
        last.style == c.style =>
        runs[runs.length() - 1] = { ..last, last: at.col, }
      _ =>
        runs.push({ row: at.row, first: at.col, last: at.col, style: c.style, })
    }
  }
  assert_eq(sheet.style_runs(r), runs, msg=step)
}

///|
/// 書式だけのセル（書式の番号は 0〜2 で、帯がつながりやすい）か、数を持つセル。
/// 値の空いた中身のセル（式だけ、メモだけ、読みだけ）も混ぜる。帯に入れると欄が消えるセル。
fn random_cell(rand : Rand) -> Cell {
  let style = rand.int(3)
  match rand.int(12) {
    0 | 1 | 2 => Cell::new(Number(rand.int(100).to_double()), style~)
    3 => Cell::new(Empty, formula=Formula::normal("1+1"), style~)
    4 =>
      Cell::new(Empty, note=Memo({ author: "a", at: None, text: "n", }), style~)
    5 => Cell::new(Empty, phonetic="よみ", style~)
    _ => Cell::new(Empty, style~)
  }
}

///|
/// 行か列の編集を素朴な表に当てる。セルは edit.cell で動かし、挿入では手前（at が 0 なら、動いた後の次）の
/// 書式のあるセルの書式を、入れた所へ写す（行と列の挿入と、帯の挿入の決まり）。
fn naive_line_edit(naive : Naive, edit : LineEdit) -> Unit {
  let moved : Map[CellRef, Cell] = Map([])
  for at, c in naive.cells {
    if edit.cell(at) is Some(t) {
      moved[t] = c
    }
  }
  if edit is Insert(at~, count~, ..) &&
    (if at > 0 { Some(at - 1) } else { edit.index(0) }) is Some(from) {
    let copies = []
    for t, c in moved {
      if edit.pos(t) == from && edit.in_band(t) && c.style != 0 {
        for k in 0..<count {
          copies.push(
            (edit.with_pos(t, at + k), Cell::new(Empty, style=c.style)),
          )
        }
      }
    }
    for p in copies {
      moved[p.0] = p.1
    }
  }
  naive.cells.clear()
  for at, c in moved {
    naive.cells[at] = c
  }
}

///|
fn random_line_edit(rand : Rand) -> LineEdit {
  let axis : Axis = if rand.int(2) == 0 { Rows } else { Cols }
  let at = rand.int(if axis is Rows { rows_n } else { cols_n })
  let count = 1 + rand.int(3)
  let across : Across = if rand.int(3) == 0 {
    let first = rand.int(6)
    Band(first~, last=first + rand.int(5))
  } else {
    Whole
  }
  if rand.int(2) == 0 {
    Insert(axis~, at~, count~, across~)
  } else {
    Delete(axis~, at~, count~, across~)
  }
}

///|
fn random_range(rand : Rand) -> Range {
  let row = rand.int(rows_n - 2)
  let col = rand.int(cols_n - 3)
  {
    start: { row, col, },
    end: { row: row + rand.int(3), col: col + rand.int(4), },
  }
}

///|
let keep : (String, String, Int32, Int32) -> String? = (text, _, _, _) => {
  Some(text)
}

///|
test "書式の帯: 乱数の編集を重ねても、セルの見え方は素朴な表と同じで、帯の決まりを守る" {
  for seed in 1..<=40 {
    let rand : Rand = { seed: seed.to_uint64(), }
    let book = Workbook::new()
    book.add_sheet(SheetDraft::new("S")).unwrap() |> ignore
    let sheet = book.sheet("S").unwrap()
    let naive : Naive = { cells: Map([]), }
    for step in 0..<120 {
      let label = "seed=\{seed} step=\{step}"
      match rand.int(10) {
        0 | 1 | 2 | 3 => {
          let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
          let cell = random_cell(rand)
          sheet.set(at, cell).unwrap()
          naive.cells[at] = cell
        }
        4 => {
          let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
          sheet.remove(at)
          naive.cells.remove(at)
        }
        5 => {
          // 横に続く書式だけのセルを置き、帯を作る
          let row = rand.int(rows_n)
          let col = rand.int(cols_n - 4)
          let style = rand.int(3)
          // 半分は、ファイルを読むときと同じ RowWriter で置く
          let writer = if rand.int(2) == 0 {
            // ブックのシートを包んだ下書き（whitebox だけで組める）。読み込みと同じ RowWriter を取るため
            let draft : SheetDraft = { sheet, added: false, reshaped: 0, }
            Some(draft.row_writer(row))
          } else {
            None
          }
          for c in col..<(col + 1 + rand.int(5)) {
            let at : CellRef = { row, col: c, }
            let cell = sheet.blank(style)
            match writer {
              Some(w) => w.set_blank(c, style).unwrap()
              None => sheet.set(at, cell).unwrap()
            }
            naive.cells[at] = cell
          }
        }
        6 | 7 => {
          let edit = random_line_edit(rand)
          book.setup_writer().apply_line_edit("S", edit, keep).unwrap()
          |> ignore
          naive_line_edit(naive, edit)
        }
        8 => {
          let from = random_range(rand)
          let m : RangeMove = {
            from_sheet: "S",
            from,
            to_sheet: "S",
            to: { row: rand.int(rows_n - 2), col: rand.int(cols_n - 4), },
          }
          book
          .setup_writer()
          .apply_move(m, { stay: keep, moving: keep, })
          .unwrap()
          |> ignore
          let moved : Map[CellRef, Cell] = Map([])
          for at, c in naive.cells {
            match m.moved("S", at) {
              Some(t) => moved[t] = c
              None => if !m.overwritten("S", at) { moved[at] = c }
            }
          }
          // 動いたセルは、動かないセルを上書きする
          for at, c in naive.cells {
            if m.moved("S", at) is Some(t) {
              moved[t] = c
            }
          }
          naive.cells.clear()
          moved.each((k, v) => naive.cells[k] = v)
        }
        _ => {
          let range = random_range(rand)
          let height = range.end.row - range.start.row + 1
          let rows = Array::makei(height, i => range.start.row + i)
          // 並べ替え（後ろから選んで入れ替える）
          for i = height - 1; i > 0; i = i - 1 {
            let k = rand.int(i + 1)
            let t = rows[i]
            rows[i] = rows[k]
            rows[k] = t
          }
          let order : RowOrder = { sheet: "S", range, rows, }
          book.setup_writer().apply_row_order(order, keep).unwrap() |> ignore
          let moved : Map[CellRef, Cell] = Map([])
          for at, c in naive.cells {
            moved[order.moved("S", at).unwrap_or(at)] = c
          }
          naive.cells.clear()
          moved.each((k, v) => naive.cells[k] = v)
        }
      }
      same_as_naive(sheet, naive, label)
    }
  }
}

///|
test "書式の帯: 行と列を消して元に戻すと、帯も元の形に戻る" {
  for seed in 1..<=20 {
    let rand : Rand = { seed: seed.to_uint64(), }
    let book = Workbook::new()
    book.add_sheet(SheetDraft::new("S")).unwrap() |> ignore
    let sheet = book.sheet("S").unwrap()
    let naive : Naive = { cells: Map([]), }
    for _ in 0..<60 {
      let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
      let cell = random_cell(rand)
      sheet.set(at, cell).unwrap()
      naive.cells[at] = cell
    }
    for step in 0..<10 {
      let label = "seed=\{seed} step=\{step}"
      let edit = match random_line_edit(rand) {
        Insert(axis~, at~, count~, across~)
        | Delete(axis~, at~, count~, across~) =>
          LineEdit::Delete(axis~, at~, count~, across~)
      }
      let (_, deleted) = book
        .setup_writer()
        .delete_lines("S", edit, keep)
        .unwrap()
      if check_runs(sheet) is Some(e) {
        fail("\{label} 消した後: \{e}")
      }
      book.setup_writer().undo_delete(deleted.unwrap(), keep).unwrap() |> ignore
      same_as_naive(sheet, naive, label)
    }
  }
}

///|
/// changed_cells の答えを、セルを 1 つずつ get で引いて作る。
fn naive_changed(
  before : Sheet,
  after : Sheet,
  same : (Cell, Cell) -> Bool,
) -> Array[CellRef] {
  let set : Map[CellRef, Bool] = Map([])
  for p in after.cells() {
    match before.get(p.0) {
      Some(c) => if !same(c, p.1) { set[p.0] = true }
      None => set[p.0] = true
    }
  }
  for p in before.cells() {
    if after.get(p.0) is None {
      set[p.0] = true
    }
  }
  let out = set.keys().collect()
  out.sort_by((a, b) => Compare::compare(a, b))
  out
}

///|
test "Sheet::changed_cells は、セルを 1 つずつ get で引いて比べた答えと同じ" {
  // (名前, same)。同じ Cell を同じと答える比べ方だけを渡す
  let sames : Array[(String, (Cell, Cell) -> Bool)] = [
    ("等しい", (a, b) => a == b),
    ("値と書式", (a, b) => a.value == b.value && a.style == b.style),
  ]
  for seed in 1..<=40 {
    let rand : Rand = { seed: seed.to_uint64(), }
    let book = Workbook::new()
    book.add_sheet(SheetDraft::new("A")).unwrap() |> ignore
    book.add_sheet(SheetDraft::new("B")).unwrap() |> ignore
    let a = book.sheet("A").unwrap()
    let b = book.sheet("B").unwrap()
    for _ in 0..<80 {
      let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
      let cell = random_cell(rand)
      a.set(at, cell).unwrap()
      b.set(at, cell).unwrap()
    }
    for _ in 0..<(1 + rand.int(8)) {
      match rand.int(4) {
        0 => {
          let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
          b.set(at, random_cell(rand)).unwrap()
        }
        1 => {
          // 1 つのセルか、行のセルを全部消す（元にだけある行を作る）
          let row = rand.int(rows_n)
          if rand.int(2) == 0 {
            b.remove({ row, col: rand.int(cols_n), })
          } else {
            for p in b.row_cells(row) {
              b.remove({ row, col: p.0, })
            }
          }
        }
        2 => {
          let at : CellRef = { row: rand.int(rows_n), col: rand.int(cols_n), }
          // 同じ中身の別の Cell に置き換える（変わったセルに数えない）
          if b.get(at) is Some(c) {
            b.set(at, c.with_style(c.style)).unwrap()
          }
        }
        _ =>
          book
          .setup_writer()
          .apply_line_edit("B", random_line_edit(rand), keep)
          .unwrap()
          |> ignore
      }
    }
    for s in sames {
      assert_eq(
        a.changed_cells(b, s.1),
        naive_changed(a, b, s.1),
        msg="seed=\{seed} \{s.0}",
      )
      // 向きを替えても同じ番地
      assert_eq(
        b.changed_cells(a, (x, y) => (s.1)(y, x)),
        naive_changed(a, b, s.1),
        msg="seed=\{seed} \{s.0} 逆",
      )
    }
  }
}
