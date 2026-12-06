///|
/// シートの XML に似た文字列を作る。rows 行 × cols 列のセル。
fn sheet_xml(rows : Int32, cols : Int32) -> String {
  let buf = StringBuilder()
  buf.write_string(
    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\r\n<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheetData>",
  )
  for r in 1..<=rows {
    buf.write_string("<row r=\"\{r}\" spans=\"1:\{cols}\">")
    for c in 0..<cols {
      let col = Int32::unsafe_to_char(65 + c % 26)
      if c % 3 == 0 {
        buf.write_string(
          "<c r=\"\{col}\{r}\" s=\"3\" t=\"s\"><v>\{r * c}</v></c>",
        )
      } else if c % 3 == 1 {
        buf.write_string(
          "<c r=\"\{col}\{r}\" s=\"5\"><f t=\"shared\" si=\"\{c}\"/><v>\{r}.5</v></c>",
        )
      } else {
        buf.write_string("<c r=\"\{col}\{r}\" s=\"7\"/>")
      }
    }
    buf.write_string("</row>")
  }
  buf.write_string("</sheetData></worksheet>")
  buf.to_string()
}

///|
test "bench: 10MB のシートを木で読み、書き戻す" (b : @bench.T) {
  let src = sheet_xml(10000, 30)
  let bytes = @utf8.encode(src)
  b.bench(name="decode+parse \{bytes.length()} bytes", () => {
    b.keep(try! @xml.parse_bytes(bytes))
  })
  let doc = try! @xml.parse_bytes(bytes)
  b.bench(name="to_bytes", () => b.keep(doc.to_bytes()))
  b.bench(name="pull", () => {
    let r = @xml.Reader(bytes)
    let mut n = 0
    while (try! r.next()) is Some(_) {
      n += 1
    }
    b.keep(n)
  })
}
