///|
/// URL の %xx の逃がし方。ブックのモデルに依らない文字列の変換で、どのパッケージからも使えるよう依存を持たない。

///|
/// s を %xx に逃がす。keep が真の文字はそのまま、ほかの文字は UTF-8 のバイトごとに `%` と大文字の 16 進の 2 桁にする。
/// 対になっていないサロゲートは、ブラウザの URLSearchParams と同じく U+FFFD のバイトにする（@utf8.encode は native で
/// それを abort する。"invalid surrogate pair"、MoonBit 1.0.0-rc1、2026-12 に native で確認）。
/// ASCII でない文字は、keep によらず逃がす（残すと、逃がした文字列が ASCII でなくなる）。
pub fn percent_encode(s : String, keep : (Char) -> Bool) -> String {
  let out = StringBuilder()
  let hex = "0123456789ABCDEF"
  for c in s {
    if c.to_int() < 0x80 && keep(c) {
      out.write_char(c)
      continue
    }
    for b in utf8_bytes(c) {
      out.write_char('%')
      out.write_char(hex[b >> 4].unsafe_to_char())
      out.write_char(hex[b & 15].unsafe_to_char())
    }
  }
  out.to_string()
}

///|
/// 文字の UTF-8 のバイト。対になっていないサロゲートは U+FFFD のバイト。
fn utf8_bytes(c : Char) -> Array[Int32] {
  let u = c.to_int()
  let u = if u >= 0xD800 && u <= 0xDFFF { 0xFFFD } else { u }
  if u < 0x80 {
    [u]
  } else if u < 0x800 {
    [0xC0 | (u >> 6), 0x80 | (u & 0x3F)]
  } else if u < 0x10000 {
    [0xE0 | (u >> 12), 0x80 | ((u >> 6) & 0x3F), 0x80 | (u & 0x3F)]
  } else {
    [
      0xF0 | (u >> 18),
      0x80 | ((u >> 12) & 0x3F),
      0x80 | ((u >> 6) & 0x3F),
      0x80 | (u & 0x3F),
    ]
  }
}
