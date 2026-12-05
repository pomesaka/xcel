///|
/// 手元の確かめ。ブックの 1 つのセルに数を書き、変えたセルと下流だけを src/calc で計算して保存する。
/// 保存したブックを `xcel diff <元> <out>` で比べ、変えたセルと下流の式のほかが変わらないことを確かめるのに使う。
/// 取引先のブックを使うので、セルの値とシート名は出さず、件数だけを出す。
///
/// `moon run cmd/write-check --target native --release -- <xlsx> <out> <シートの位置> <A1> <数>`
async fn main {
  let args = @env.args()
  guard args is [_, path, out, sheet_index, a1, number] else {
    println("usage: write-check <xlsx> <out> <sheet index> <A1> <number>")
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
    calc.set_cell(sheet.name(), at, { value: Number(x), formula: None, style, }) {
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
