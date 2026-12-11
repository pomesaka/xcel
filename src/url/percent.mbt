///|
/// URL の %xx の逃がし方と戻し方。ブックのモデルに依らない文字列の変換で、どのパッケージからも使えるよう xcel のほかの
/// パッケージに依存しない。

///|
/// s を %xx に逃がす。keep が真の文字はそのまま、ほかの文字は UTF-8 のバイトごとに `%` と大文字の 16 進の 2 桁にする。
/// 対になっていないサロゲートは、ブラウザの URLSearchParams と同じく U+FFFD のバイトにする（@utf8.encode は native で
/// それを abort する。"invalid surrogate pair"、MoonBit 1.0.0-rc1、2026-12 に native で確認）。
/// ASCII でない文字は、keep によらず逃がす（残すと、逃がした文字列が ASCII でなくなる）。
/// keep が `+` か `%` を残すと、percent_decode で同じ値に戻らない（`+` は空白に、`%xx` はバイトに戻す）。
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

///|
/// percent_encode の逆。%xx をバイトに戻し、UTF-8 として読む。form なら + を空白にする（クエリとフォームの書き方）。
/// URL の path は + を空白にしないので、form を偽にして読む（`C++.md` を `C  .md` にしない）。%xx の形でない % は
/// そのまま残し、UTF-8 として読めないバイトは U+FFFD にする。
pub fn percent_decode(s : String, form~ : Bool = true) -> String {
  let bytes : Array[Byte] = []
  // バイトにするのは percent_encode と同じ utf8_bytes（対の無いサロゲートでも abort しない）
  let src : Array[Int32] = []
  for c in s {
    src.append(utf8_bytes(c))
  }
  let mut i = 0
  while i < src.length() {
    let b = src[i]
    if b == '%'.to_int() && i + 2 < src.length() {
      match (hex(src[i + 1]), hex(src[i + 2])) {
        (Some(h), Some(l)) => {
          bytes.push((h * 16 + l).to_byte())
          i = i + 3
          continue
        }
        _ => ()
      }
    }
    bytes.push(if form && b == '+'.to_int() { b' ' } else { b.to_byte() })
    i = i + 1
  }
  @utf8.decode_lossy(Bytes::from_array(bytes))
}

///|
fn hex(c : Int32) -> Int32? {
  if c >= 48 && c <= 57 {
    Some(c - 48)
  } else if c >= 97 && c <= 102 {
    Some(c - 87)
  } else if c >= 65 && c <= 70 {
    Some(c - 55)
  } else {
    None
  }
}
