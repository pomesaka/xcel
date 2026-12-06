///|
/// 手元の確かめ。ブックの 1 つのセルに数を書き、変えたセルと下流だけを src/calc で計算して保存する。
/// 保存したブックを `xcel diff <元> <out>` で比べ、変えたセルと下流の式のほかが変わらないことを確かめるのに使う。
/// 取引先のブックを使うので、セルの値とシート名は出さず、件数だけを出す。
///
/// `moon run cmd/write-check --target native --release -- <xlsx> <out> <シートの位置> <A1> <数>`
///
/// 行の挿入か削除を当てて保存し、読み直したモデルが今のモデルと同じかを数える形もある。
/// `moon run cmd/write-check --target native --release -- <xlsx> <out> <シートの位置> insert|delete <行（1 から）> <行の数>`
/// 列は insert-cols|delete-cols <列（1 から）> <列の数>。
async fn main {
  let args = @env.args()
  if args
    is [
      _,
      path,
      out,
      sheet_index,
      "insert"
      | "delete"
      | "insert-cols"
      | "delete-cols" as kind,
      row,
      count,
    ] {
    row_edit(path, out, sheet_index, kind, row, count)
    return
  }
  guard args is [_, path, out, sheet_index, a1, number] else {
    println(
      "usage: write-check <xlsx> <out> <sheet index> <A1> <number>\n       write-check <xlsx> <out> <sheet index> insert|delete|insert-cols|delete-cols <row or column from 1> <count>",
    )
    @env.exit(2)
  }
  let book = @xlsx.Book::open(@fs.read_binary(path)) catch {
    e => die("読めない: \{e}")
  }
  guard book.workbook.sheet_at(@string.parse_int(sheet_index) catch { _ => -1 })
    is Some(sheet) else {
    die("シートの位置が無い")
  }
  guard @core.CellRef::parse(a1) is Some(at) else { die("A1 の形でない") }
  let x = @string.parse_double(number) catch { _ => die("数でない") }
  let calc = @calc.Calc::new(book.workbook, today=0)
  let missing = calc.recalc_missing()
  let style = match sheet.get(at) {
    Some(c) => c.style
    None => 0
  }
  let report = match
    calc.set_cell(sheet.name(), at, @core.Cell::new(Number(x), style~)) {
    Ok(r) => r
    Err(_) =>
      die(
        "書けない（シートが無いか、配列数式の範囲の中）",
      )
  }
  // 値の無い式を埋めたときと、書いたセルの下流で計算できなかった式が残ったときだけ、Excel に計算し直させる
  let stale = !missing.stale.is_empty() || !report.stale.is_empty()
  let bytes = book.save(full_calc_on_load=stale) catch {
    e => die("保存できない: \{e}")
  }
  let f = @fs.create(out, allow_existing=true)
  f.write(bytes)
  f.close()
  println(
    "埋めた式 \{missing.changed.length()}、下流で値の変わった式 \{report.changed.length()}、下流で計算できなかった式 \{report.stale.length()}",
  )
}

///|
fn[T] die(message : String) -> T {
  println(message)
  @env.exit(1)
}

///|
/// 行の編集を当て、保存して読み直し、セル（値、式、書式）と行の情報が今のモデルと食い違う数を出す。
/// 断られたら理由を出す。理由は部品の名前と要素の名前で、セルの値とシート名は含まない
/// （シートは位置で指し、式の読めないセルは edit_lines の Err の種類だけを出す）。
async fn row_edit(
  path : String,
  out : String,
  sheet_index : String,
  kind : String,
  row : String,
  count : String,
) -> Unit {
  let book = @xlsx.Book::open(@fs.read_binary(path)) catch {
    e => die("読めない: \{e}")
  }
  guard book.workbook.sheet_at(@string.parse_int(sheet_index) catch { _ => -1 })
    is Some(sheet) else {
    die("シートの位置が無い")
  }
  let at = (@string.parse_int(row) catch { _ => die("行が数でない") }) - 1
  let n = @string.parse_int(count) catch {
    _ => die("行の数が数でない")
  }
  let axis : @core.Axis = if kind.has_suffix("-cols") { Cols } else { Rows }
  let edit : @core.LineEdit = if kind.has_prefix("insert") {
    Insert(axis~, at~, count=n, across=Whole)
  } else {
    Delete(axis~, at~, count=n, across=Whole)
  }
  book.check_line_edit(sheet.name(), edit) catch {
    e => die("編集の前の確かめで断る: \{e}")
  }
  let calc = @calc.Calc::new(book.workbook, today=0)
  let report = match calc.edit_lines(sheet.name(), edit) {
    Ok(r) => r.0
    Err(Model(SplitsArray(_, _))) =>
      die("断る: 配列数式の一部を動かす")
    Err(Model(UnreadableFormula(_, _))) =>
      die("断る: 読めない式がある")
    Err(Model(OutOfBounds(_))) => die("断る: 範囲の外")
    Err(_) => die("断る")
  }
  let bytes = book.save(full_calc_on_load=!report.stale.is_empty()) catch {
    e => die("保存できない: \{e}")
  }
  let f = @fs.create(out, allow_existing=true)
  f.write(bytes)
  f.close()
  let reopened = @xlsx.Book::open(bytes) catch {
    e => die("読み直せない: \{e}")
  }
  let mut cells = 0
  let mut mismatched = 0
  let mut rows = 0
  for s in book.workbook.sheets() {
    guard reopened.workbook.sheet(s.name()) is Some(r) else {
      die("読み直したブックにシートが無い")
    }
    for p in s.cells() {
      cells += 1
      if r.get(p.0) != Some(p.1) {
        mismatched += 1
      }
    }
    if r.cells().count() != s.cells().count() {
      mismatched += 1
    }
    if r.rows_with_info() != s.rows_with_info() {
      rows += 1
    }
  }
  println(
    "セル \{cells}、読み直して食い違うセル \{mismatched}、行の情報が食い違うシート \{rows}、下流で値の変わった式 \{report.changed.length()}、計算できなかった式 \{report.stale.length()}",
  )
}
