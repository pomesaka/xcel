///|
/// 読めない xlsx。part は誤りのあった部品の名前（`xl/worksheets/sheet1.xml` など）。全体の誤りなら空。
pub(all) suberror XlsxError {
  XlsxError(part~ : String, message~ : String)
}

///|
pub impl Show for XlsxError with fn output(self, logger) {
  let XlsxError(part~, message~) = self
  if part.is_empty() {
    logger.write_string("xlsx: \{message}")
  } else {
    logger.write_string("xlsx: \{part}: \{message}")
  }
}
