///|
/// 読めない XML。offset は誤りを見つけた位置で、parse では UTF-16 の位置、parse_bytes ではバイト位置。
pub(all) suberror XmlError {
  XmlError(offset~ : Int32, message~ : String)
}

///|
pub impl Show for XmlError with fn output(self, logger) {
  let XmlError(offset~, message~) = self
  logger.write_string("xml: \{message} at offset \{offset}")
}
