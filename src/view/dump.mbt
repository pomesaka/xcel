///|
/// dump の欄の中の、タブ、改行、復帰、逆スラッシュを `\t` `\n` `\r` `\\` に逃がす。
/// 1 セルが必ず 1 行になり、欄の区切りのタブと混ざらない。
pub fn escape_field(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    match c {
      '\\' => buf.write_string("\\\\")
      '\t' => buf.write_string("\\t")
      '\n' => buf.write_string("\\n")
      '\r' => buf.write_string("\\r")
      _ => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// 式の欄の綴り。普通の式は `=式`、配列数式は Excel の画面と同じ `{=式}`。
pub fn formula_text(f : @core.Formula) -> String {
  match f.kind {
    Normal => "=" + f.text
    Array(_) => "{=" + f.text + "}"
    Spill(_) => "=" + f.text
  }
}

///|
/// ブック全体を、1 セル 1 行のテキストにする。行は `シート名!A1<TAB>表示の文字`、式があれば
/// さらに `<TAB>=式`。シートはブックの順、シートの中は行の順、行の中は列の順。
/// 値も式も無いセル（書式だけのセル）は出さない。各行は改行で終わる。
/// 同じブックなら同じ文字になる（jj や Git で差分を読むため）。
pub fn dump(wb : @core.Workbook) -> String {
  let buf = StringBuilder()
  for sheet in wb.sheets() {
    let name = escape_field(sheet.name())
    for p in sheet.cells() {
      let (at, _) = p
      match cell_view(wb, sheet, at) {
        None => ()
        Some(v) => {
          buf.write_string(
            name + "!" + at.to_a1() + "\t" + escape_field(v.text),
          )
          match v.formula {
            Some(f) => buf.write_string("\t" + escape_field(formula_text(f)))
            None => ()
          }
          buf.write_char('\n')
        }
      }
    }
  }
  buf.to_string()
}
