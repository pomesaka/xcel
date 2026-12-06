///|
/// 手元の計測。xcel-serve が開くときと同じ順（xlsx を読む、Calc::new、recalc_missing）を n 回くり返し、
/// 段ごとの時間の中央値をミリ秒で出す。取引先のブックを使うので、値や名前は出さない。
/// くり返すので、`sample` などのプロファイラを当てて、どこで時間を使うかも見られる。
///
/// 3 つ目の引数を渡すと、その段で止める。
/// - read: ファイルを読むだけ
/// - inflate: いちばん大きいシートの部品を、展開の大きさの配列 1 つに展開して持つ（Book::open が部品を展開するのと同じ形）
/// - parse: inflate に加えて、その部品を XML の読み手で終わりまで読む。モデルには入れない
/// - xlsx: Book::open まで
/// - xlsx-all: Book::open を n 回して、開いた本を全部持つ
/// - exprs: Book::open の後、セルの式を全部 @formula.parse して、n 組を持つ
/// - new: Calc::new まで
/// - new-all: Book::open と Calc::new を n 回して、開いた本と Calc を全部持つ
/// - save: 開いた後にセルを 1 つ書き換えて、n 回保存する（save_once）。時間は中央値
/// - calc: 開いた後の再計算と書き込みの時間を測る（calc_times）
/// - edit: 開いた後の行と列の挿入と削除、範囲の移動と元に戻すの時間を測る（edit_times）
///
/// 止めた後、標準出力に `ready` を出して 60 秒待つ。`scripts/open-footprint.sh`がその間に vmmap で footprint を読む。
///
/// `moon run cmd/open-bench --target native --release -- <xlsx> [n] [read|inflate|parse|xlsx|new]`
async fn main {
  let args = @env.args()
  guard args.length() >= 2 else {
    println("usage: open-bench <xlsx> [n] [read|inflate|parse|xlsx|new]")
    @env.exit(2)
  }
  let n = if args.length() >= 3 {
    @string.parse_int(args[2]) catch {
      _ => 5
    }
  } else {
    5
  }
  let stop = if args.length() >= 4 { args[3] } else { "" }
  let bytes = @fs.read_binary(args[1])
  if stop == "read" {
    hold("{\"bytes\": \{bytes.length()}}")
    return
  }
  if stop == "dropped" {
    // 展開して捨てた後。捨てた配列が OS に返るなら、footprint は read に戻り、peak だけが残る
    let mut len = 0
    for _ in 0..<n {
      len = (largest_sheet(bytes) catch { _ => b"" }).length()
    }
    hold("{\"part_bytes\": \{len}}")
    return
  }
  if stop == "inflate" || stop == "parse" {
    let part = largest_sheet(bytes) catch {
      e => {
        println("読めない: \{e}")
        @env.exit(1)
      }
    }
    let mut events = 0
    if stop == "parse" {
      let r = @xml.Reader(part)
      while (r.next() catch { _ => None }) is Some(_) {
        events += 1
      }
    }
    hold(
      "{\"part_bytes\": \{part.length()}, \"events\": \{events}, \"file_bytes\": \{bytes.length()}}",
    )
    return
  }
  if stop == "exprs" {
    // 式を全部読んで、n 組を持つ。1 組と 2 組の footprint の差が、式の木の大きさ
    let book = @xlsx.Book::open(bytes) catch {
      e => {
        println("読めない: \{e}")
        @env.exit(1)
      }
    }
    let kept : Array[Array[@formula.Expr]] = []
    for _ in 0..<n {
      let exprs = []
      for sheet in book.workbook.sheets() {
        for x in sheet.cells() {
          if x.1.formula is Some(f) {
            exprs.push(@formula.parse(f.text)) catch {
              _ => ()
            }
          }
        }
      }
      kept.push(exprs)
    }
    // 式を同じ基準の位置へずらした綴りの種類の数。同じ形の式（下へ写した式など）が 1 つの木を共有できれば、この数まで減る。
    // WHY 基準を A1 にしない: shift はシートの外へ出た参照を #REF! にするので、上か左を指す式が #REF! にまとまり、少なく数える。
    // 基準をシートの中ほど（行 500000、列 8000）に置けば、相対の参照はシートの外へ出ない
    let shapes : @hashset.HashSet[String] = @hashset.HashSet([])
    for sheet in book.workbook.sheets() {
      for x in sheet.cells() {
        if x.1.formula is Some(f) {
          let e = @formula.parse(f.text) catch { _ => continue }
          shapes.insert(e.shift(500000 - x.0.row, 8000 - x.0.col).to_formula())
        }
      }
    }
    hold(
      "{\"n\": \{n}, \"exprs\": \{kept[0].length()}, \"shapes\": \{shapes.length()}}",
    )
    return
  }
  if stop == "save" {
    save_once(bytes, n)
    return
  }
  if stop == "calc" {
    calc_times(bytes, n)
    return
  }
  if stop == "edit" {
    edit_times(bytes, n)
    return
  }
  let t_open : Array[Double] = []
  let t_new : Array[Double] = []
  let t_missing : Array[Double] = []
  // 最後の回のブックと Calc を、待つ間も持っておく（footprint に入れるため）
  let mut last : (@xlsx.Book, @calc.Calc?)? = None
  // xlsx-all は、開いた本を全部持つ。2 冊目からの footprint の増えが、1 冊のモデルの大きさ
  let all : Array[@xlsx.Book] = []
  // new-all は、Calc も全部持つ。2 回目からの増えが、1 冊のブックと Calc の持ち続ける大きさ
  let calcs : Array[@calc.Calc] = []
  for _ in 0..<n {
    let t0 = @bench.monotonic_clock_start()
    let book = @xlsx.Book::open(bytes) catch {
      e => {
        println("読めない: \{e}")
        @env.exit(1)
      }
    }
    t_open.push(@bench.monotonic_clock_end(t0) / 1000.0)
    if stop == "xlsx" || stop == "xlsx-all" {
      last = Some((book, None))
      if stop == "xlsx-all" {
        all.push(book)
      }
      continue
    }
    let t1 = @bench.monotonic_clock_start()
    let calc = @calc.Calc::new(book.workbook, today=46357)
    t_new.push(@bench.monotonic_clock_end(t1) / 1000.0)
    last = Some((book, Some(calc)))
    if stop == "new-all" {
      all.push(book)
      calcs.push(calc)
    }
    if stop == "new" || stop == "new-all" {
      continue
    }
    let t2 = @bench.monotonic_clock_start()
    calc.recalc_missing() |> ignore
    t_missing.push(@bench.monotonic_clock_end(t2) / 1000.0)
  }
  hold(
    "{\"n\": \{n}, \"open_ms\": \{median(t_open)}, \"calc_new_ms\": \{median(t_new)}, \"recalc_missing_ms\": \{median(t_missing)}, \"kept\": \{last is Some(_)}, \"books\": \{all.length()}}",
  )
}

///|
/// サーバーが開いた後と同じ形（Book::open、Calc::new、recalc_missing）にし、セルの数がいちばん多いシートの、
/// 式の無い数のセルを 1 つ書き換えて保存する。保存したバイト列を持ったまま待つ。peak から開いた後の footprint
/// （new の段）を引いた分が、保存で増える分。
async fn save_once(bytes : Bytes, n : Int32) -> Unit {
  let book = @xlsx.Book::open(bytes) catch {
    e => {
      println("読めない: \{e}")
      @env.exit(1)
    }
  }
  let calc = @calc.Calc::new(book.workbook, today=46357)
  let missing = calc.recalc_missing()
  let sheets = book.workbook.sheets()
  guard !sheets.is_empty() else {
    println("シートが無い")
    @env.exit(1)
  }
  let mut sheet = sheets[0]
  for s in sheets {
    if s.cell_count() > sheet.cell_count() {
      sheet = s
    }
  }
  let target = sheet
    .cells()
    .find_first(x => x.1.formula is None && x.1.value is Number(_))
  guard target is Some((at, cell)) && cell.value is Number(v) else {
    println("書き換える数のセルが無い")
    @env.exit(1)
  }
  let report = match
    calc.set_cell(
      sheet.name(),
      at,
      @core.Cell::new(Number(v + 1.0), style=cell.style),
    ) {
    Ok(r) => r
    Err(_) => {
      println("書けない")
      @env.exit(1)
    }
  }
  let stale = !missing.stale.is_empty() || !report.stale.is_empty()
  // 同じ版を n 回保存する（sample を当てて内訳を見るため）。時間は中央値
  let times : Array[Double] = []
  let mut out = b""
  for _ in 0..<n {
    let t0 = @bench.monotonic_clock_start()
    out = book.save(full_calc_on_load=stale) catch {
      e => {
        println("保存できない: \{e}")
        @env.exit(1)
      }
    }
    times.push(@bench.monotonic_clock_end(t0) / 1000.0)
  }
  hold("{\"save_ms\": \{median(times)}, \"out_bytes\": \{out.length()}}")
}

///|
/// 開いた後の計算の時間（ミリ秒の中央値）。値は出さない。
/// - recalc_all を n 回
/// - 遠いセル（いちばん大きいシートの 200001 行目の A 列。下流が無い）の書き込みを 20 回
/// - 下流のいちばん多い数のセルの書き込みを 20 回。候補は、全部のシートの式の無い数のセルから等間隔に 300 個を取り、
///   書いて変わったセルの数が最も多いものにする
async fn calc_times(bytes : Bytes, n : Int32) -> Unit {
  let book = @xlsx.Book::open(bytes) catch {
    e => {
      println("読めない: \{e}")
      @env.exit(1)
    }
  }
  let calc = @calc.Calc::new(book.workbook, today=46357)
  calc.recalc_missing() |> ignore
  let t_all : Array[Double] = []
  for _ in 0..<n {
    let t = @bench.monotonic_clock_start()
    calc.recalc_all() |> ignore
    t_all.push(@bench.monotonic_clock_end(t) / 1000.0)
  }
  let sheets = book.workbook.sheets()
  let mut big = sheets[0]
  for s in sheets {
    if s.cell_count() > big.cell_count() {
      big = s
    }
  }
  // 書いて値を 2 つの間で行き来させ、時間の中央値と、最後の書き込みで変わったセルの数を返す
  let write = (sheet : String, at : @core.CellRef, base : Double, style : Int32) => {
    let times : Array[Double] = []
    let mut changed = 0
    for i in 0..<20 {
      let t = @bench.monotonic_clock_start()
      let r = calc.set_cell(
        sheet,
        at,
        @core.Cell::new(Number(base + (i % 2).to_double()), style~),
      )
      times.push(@bench.monotonic_clock_end(t) / 1000.0)
      if r is Ok(r) {
        changed = r.changed.length()
      }
    }
    (median(times), changed)
  }
  let (far, _) = write(big.name(), { row: 200000, col: 0, }, 1.0, 0)
  let numbers : Array[(String, @core.CellRef, Double, Int32)] = []
  for s in sheets {
    for x in s.cells() {
      if x.1.formula is None && x.1.value is Number(v) {
        numbers.push((s.name(), x.0, v, x.1.style))
      }
    }
  }
  let step = @cmp.maximum(1, numbers.length() / 300)
  let mut best = -1
  let mut best_changed = -1
  for i = 0; i < numbers.length(); i = i + step {
    let (name, at, v, style) = numbers[i]
    let changed = match
      calc.set_cell(name, at, @core.Cell::new(Number(v + 1.0), style~)) {
      Ok(r) => r.changed.length()
      Err(_) => -1
    }
    calc.set_cell(name, at, @core.Cell::new(Number(v), style~)) |> ignore
    if changed > best_changed {
      best = i
      best_changed = changed
    }
  }
  let (heavy, heavy_changed) = if best >= 0 {
    let (name, at, v, style) = numbers[best]
    write(name, at, v, style)
  } else {
    (0.0, 0)
  }
  // 下流のいちばん多いセルの、シートの位置と番地（値と名前は出さない）。scripts で同じセルに書いて測るのに使う
  let heavy_at = if best >= 0 {
    let (name, at, _, _) = numbers[best]
    let i = sheets.search_by(s => s.name() == name).unwrap_or(-1)
    "\"\{i}!\{at.to_a1()}\""
  } else {
    "null"
  }
  hold(
    "{\"recalc_all_ms\": \{median(t_all)}, \"far_write_ms\": \{far}, \"heavy_write_ms\": \{heavy}, \"heavy_changed\": \{heavy_changed}, \"heavy_at\": \{heavy_at}}",
  )
}

///|
/// 開いた後の、行と範囲の編集の時間（ミリ秒の中央値）。セルの数がいちばん多いシートで、300 行目に 1 行を挿して消すことと、
/// B10:C12 を B2000 へ移して元に戻すことを、それぞれ n 回くり返す。値は出さない。
async fn edit_times(bytes : Bytes, n : Int32) -> Unit {
  let book = @xlsx.Book::open(bytes) catch {
    e => {
      println("読めない: \{e}")
      @env.exit(1)
    }
  }
  let calc = @calc.Calc::new(book.workbook, today=46357)
  calc.recalc_missing() |> ignore
  let sheets = book.workbook.sheets()
  let mut big = sheets[0]
  for s in sheets {
    if s.cell_count() > big.cell_count() {
      big = s
    }
  }
  let name = big.name()
  let t_insert : Array[Double] = []
  let t_delete : Array[Double] = []
  let t_move : Array[Double] = []
  let t_undo : Array[Double] = []
  let t_col_insert : Array[Double] = []
  let t_col_delete : Array[Double] = []
  let fails = []
  for _ in 0..<n {
    let t0 = @bench.monotonic_clock_start()
    let ins = calc.edit_lines(
      name,
      Insert(axis=Rows, at=299, count=1, across=Whole),
    )
    t_insert.push(@bench.monotonic_clock_end(t0) / 1000.0)
    let t1 = @bench.monotonic_clock_start()
    let del = calc.edit_lines(
      name,
      Delete(axis=Rows, at=299, count=1, across=Whole),
    )
    t_delete.push(@bench.monotonic_clock_end(t1) / 1000.0)
    let mv : @core.RangeMove = {
      from_sheet: name,
      from: { start: { row: 9, col: 1, }, end: { row: 11, col: 2, }, },
      to_sheet: name,
      to: { row: 1999, col: 1, },
    }
    let t2 = @bench.monotonic_clock_start()
    let moved = calc.move_range(mv)
    t_move.push(@bench.monotonic_clock_end(t2) / 1000.0)
    match moved {
      Ok((_, _, m)) => {
        let t3 = @bench.monotonic_clock_start()
        let undone = calc.undo_move(m)
        t_undo.push(@bench.monotonic_clock_end(t3) / 1000.0)
        if undone is Err(_) {
          fails.push("undo_move")
        }
      }
      Err(_) => fails.push("move")
    }
    let t4 = @bench.monotonic_clock_start()
    let col_ins = calc.edit_lines(
      name,
      Insert(axis=Cols, at=5, count=1, across=Whole),
    )
    t_col_insert.push(@bench.monotonic_clock_end(t4) / 1000.0)
    let t5 = @bench.monotonic_clock_start()
    let col_del = calc.edit_lines(
      name,
      Delete(axis=Cols, at=5, count=1, across=Whole),
    )
    t_col_delete.push(@bench.monotonic_clock_end(t5) / 1000.0)
    if col_ins is Err(_) || col_del is Err(_) {
      fails.push("cols")
    }
    if ins is Err(_) {
      fails.push("insert")
    }
    if del is Err(_) {
      fails.push("delete")
    }
  }
  hold(
    "{\"insert_ms\": \{median(t_insert)}, \"delete_ms\": \{median(t_delete)}, \"move_ms\": \{median(t_move)}, \"undo_move_ms\": \{median(t_undo)}, \"col_insert_ms\": \{median(t_col_insert)}, \"col_delete_ms\": \{median(t_col_delete)}, \"fails\": \{fails.length()}}",
  )
}

///|
/// 結果の行と `ready` を出して待つ。
/// WHY println を使わない: 標準出力が端末でないと、println は終わるまで書き出さず、待つ間に読めない。
async fn hold(result : String) -> Unit {
  @stdio.stdout.text.write("\{result}\nready\n") catch {
    _ => ()
  }
  @async.sleep(60000)
}

///|
/// いちばん大きいシートの部品を、目次の展開の大きさの配列 1 つに展開する。
fn largest_sheet(bytes : Bytes) -> BytesView raise {
  let reader = @zip.DirectoryReader(bytes.length().to_uint64())
  let dir = for input = (b"" : BytesView) {
    match reader.advance(input) {
      NeedRead(r) =>
        continue bytes[r.offset().to_int():r.offset().to_int() + r.length()]
      Done(d) => break d
    }
  }
  let mut best = -1
  for i, e in dir.entries() {
    if e.name().has_prefix("xl/worksheets/") &&
      (
        best < 0 ||
        e.uncompressed_size() > dir.entries()[best].uncompressed_size()
      ) {
      best = i
    }
  }
  guard best >= 0 else { fail("no sheet") }
  let size = dir.entries()[best].uncompressed_size().to_int()
  let out = FixedArray::make(size + 1, b'\x00')
  let er = dir.open_entry(best)
  let mut pos = 0
  for input = (b"" : BytesView) {
    let step = er.step(input, out.mut_view(start=pos))
    pos += er.last_produced()
    match step {
      NeedRead(r) =>
        continue bytes[r.offset().to_int():r.offset().to_int() + r.length()]
      NeedMoreOutput => fail("no room")
      Done => break
    }
  }
  out.unsafe_reinterpret_as_bytes()[:pos]
}

///|
fn median(xs : Array[Double]) -> Double {
  if xs.is_empty() {
    return 0.0
  }
  xs.sort()
  xs[xs.length() / 2]
}
