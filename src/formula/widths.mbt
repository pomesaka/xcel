///|
/// 全角と半角（ASC、DBCS）と、文字をバイトで数える関数（LENB、LEFTB、RIGHTB、MIDB、FINDB、SEARCHB、REPLACEB）。
/// バイトの数え方は、日本語を既定の言語にした Excel（Shift_JIS の 2 バイトの文字を 2 と数える）にそろえる。
/// 根拠: LEN と LENB の文書「LENB は、DBCS の言語を既定の言語にしたときだけ、1 文字を 2 バイトと数える。
/// ほかでは LEN と同じ」（https://support.microsoft.com/en-us/office/len-lenb-functions-29236f94-cedc-429d-affd-b5e33d2c67cb）。
/// FIXME: 1 バイトと数えるのは ASCII と半角のカタカナ（U+FF61 から U+FF9F）だけにし、ほかは UTF-16 の単位ごとに 2 とした。
/// Shift_JIS に無い文字（é など）を Excel が何バイトと数えるかは確かめていない

///|
/// 半角のカタカナ（U+FF61 から U+FF9F）が表す全角の文字。
let halfwidth_kana : Array[Int32] = [
  0x3002, 0x300C, 0x300D, 0x3001, 0x30FB, 0x30F2, 0x30A1, 0x30A3, 0x30A5, 0x30A7,
  0x30A9, 0x30E3, 0x30E5, 0x30E7, 0x30C3, 0x30FC, 0x30A2, 0x30A4, 0x30A6, 0x30A8,
  0x30AA, 0x30AB, 0x30AD, 0x30AF, 0x30B1, 0x30B3, 0x30B5, 0x30B7, 0x30B9, 0x30BB,
  0x30BD, 0x30BF, 0x30C1, 0x30C4, 0x30C6, 0x30C8, 0x30CA, 0x30CB, 0x30CC, 0x30CD,
  0x30CE, 0x30CF, 0x30D2, 0x30D5, 0x30D8, 0x30DB, 0x30DE, 0x30DF, 0x30E0, 0x30E1,
  0x30E2, 0x30E4, 0x30E6, 0x30E8, 0x30E9, 0x30EA, 0x30EB, 0x30EC, 0x30ED, 0x30EF,
  0x30F3, 0x309B, 0x309C,
]

///|
const HALF_DAKUTEN : Int32 = 0xFF9E

///|
const HALF_HANDAKUTEN : Int32 = 0xFF9F

///|
/// 全角の文字を表す半角のカタカナ。無ければ None。
fn kana_to_half(u : Int32) -> Int32? {
  for i, f in halfwidth_kana {
    if f == u {
      return Some(0xFF61 + i)
    }
  }
  None
}

///|
/// 濁点（゛）を付けられる全角のカタカナか（カからト、ハからホ、ウ）。
fn kana_takes_dakuten(u : Int32) -> Bool {
  (u >= 0x30AB && u <= 0x30C8) || (u >= 0x30CF && u <= 0x30DB) || u == 0x30A6
}

///|
/// ASC(text)。全角（2 バイト）の英数字、記号、空白、カタカナを半角（1 バイト）にする。濁点と半濁点の付いた
/// カタカナは、半角の文字と半角の濁点の 2 文字になる。半角の無い文字（ひらがな、漢字など）は変えない。
/// 根拠: ASC の文書「DBCS の言語で、全角（2 バイト）の文字を半角（1 バイト）の文字にする」
/// （https://support.microsoft.com/en-us/office/asc-function-0b6abf1c-c663-4004-a964-ebc00b723266）。
/// FIXME: 全角の英数字と記号は Unicode の全角の形（U+FF01 から U+FF5E）を ASCII にした。￥（U+FFE5）などの
/// Shift_JIS に特有の対応は持たない。実機で確かめていない
fn asc_text(s : String) -> String {
  let buf = StringBuilder()
  for c in s {
    let u = c.to_int()
    if u >= 0xFF01 && u <= 0xFF5E {
      buf.write_char((u - 0xFEE0).unsafe_to_char())
    } else if u == 0x3000 {
      buf.write_char(' ')
    } else if kana_to_half(u) is Some(h) {
      buf.write_char(h.unsafe_to_char())
    } else if u == 0x30F4 {
      // ヴ
      buf.write_char((0xFF73).unsafe_to_char())
      buf.write_char(HALF_DAKUTEN.unsafe_to_char())
    } else if kana_takes_dakuten(u - 1) && kana_to_half(u - 1) is Some(h) {
      buf.write_char(h.unsafe_to_char())
      buf.write_char(HALF_DAKUTEN.unsafe_to_char())
    } else if u - 2 >= 0x30CF &&
      u - 2 <= 0x30DB &&
      kana_to_half(u - 2) is Some(h) {
      buf.write_char(h.unsafe_to_char())
      buf.write_char(HALF_HANDAKUTEN.unsafe_to_char())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// DBCS(text)。ASC の逆。半角の英数字、記号、空白、カタカナを全角にする。半角のカタカナの後の半角の濁点と
/// 半濁点は、付けられる文字なら 1 文字にまとめる。
/// 根拠: DBCS の文書「DBCS の言語で、半角（1 バイト）の文字を全角（2 バイト）の文字にする」
/// （https://support.microsoft.com/en-us/office/dbcs-function-a4025e73-63d2-4958-9423-21a24794c9e5）。
/// FIXME: ASC と同じく、Unicode の全角の形に写した。実機で確かめていない
fn dbcs_text(s : String) -> String {
  let cs = s.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < cs.length() {
    let u = cs[i].to_int()
    i += 1
    if u >= 0x21 && u <= 0x7E {
      buf.write_char((u + 0xFEE0).unsafe_to_char())
    } else if u == 0x20 {
      buf.write_char('\u{3000}')
    } else if u >= 0xFF61 && u <= 0xFF9F {
      let f = halfwidth_kana[u - 0xFF61]
      let next = if i < cs.length() { cs[i].to_int() } else { -1 }
      if next == HALF_DAKUTEN && f == 0x30A6 {
        buf.write_char('\u{30F4}')
        i += 1
      } else if next == HALF_DAKUTEN && kana_takes_dakuten(f) {
        buf.write_char((f + 1).unsafe_to_char())
        i += 1
      } else if next == HALF_HANDAKUTEN && f >= 0x30CF && f <= 0x30DB {
        buf.write_char((f + 2).unsafe_to_char())
        i += 1
      } else {
        buf.write_char(f.unsafe_to_char())
      }
    } else {
      buf.write_char(cs[i - 1])
    }
  }
  buf.to_string()
}

///|
/// 1 文字のバイト数。
fn byte_width(c : Char) -> Int32 {
  let u = c.to_int()
  if u < 0x80 || (u >= 0xFF61 && u <= 0xFF9F) {
    1
  } else {
    2 * c.utf16_len()
  }
}

///|
fn byte_length(s : StringView) -> Int32 {
  let mut n = 0
  for c in s {
    n += byte_width(c)
  }
  n
}

///|
/// from バイト目（0 から）から n バイトの文字。2 バイトの文字の片方だけが入るなら、入るバイトを空白にする。
/// FIXME: 文字の途中で切ったときに空白にするのは、日本語版の Excel の振る舞いとして覚えていたもので、確かめていない
fn take_bytes(s : String, from : Int32, n : Int32) -> String {
  let end = from + n
  let buf = StringBuilder()
  let mut at = 0
  for c in s {
    let w = byte_width(c)
    let lo = @cmp.maximum(at, from)
    let hi = @cmp.minimum(at + w, end)
    if lo == at && hi == at + w {
      buf.write_char(c)
    } else if hi > lo {
      buf.write_string(" ".repeat(hi - lo))
    }
    at += w
    if at >= end {
      break
    }
  }
  buf.to_string()
}

///|
/// s の bytes バイト目（1 から）を含む文字の、UTF-16 での位置。
fn byte_to_index(s : String, bytes : Int32) -> Int32 {
  let mut at = 0
  let mut idx = 0
  for c in s {
    if at + byte_width(c) >= bytes {
      return idx
    }
    at += byte_width(c)
    idx += c.utf16_len()
  }
  idx
}

///|
/// widths.mbt の関数の仕様。
fn bytes_specs() -> Array[FnSpec] {
  [
    spec(
      "ASC",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        Scalar(Text(asc_text(text_arg(args, 0, ctx))))
      }),
    ),
    spec("DBCS", Documented(["text"]), Native(impl_dbcs)),
    spec("JIS", Documented(["text"]), Native(impl_dbcs)),
    // 根拠: LEN と LENB の文書（https://support.microsoft.com/en-us/office/len-lenb-functions-29236f94-cedc-429d-affd-b5e33d2c67cb）
    spec(
      "LENB",
      Unchecked,
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(byte_length(text_arg(args, 0, ctx)).to_double())
      }),
    ),
    spec("LEFTB", Unchecked, by_name("LEFTB", impl_leftb)),
    spec("RIGHTB", Unchecked, by_name("RIGHTB", impl_leftb)),
    // 根拠: MID と MIDB の文書「start_num が 1 より小さいか num_bytes が負なら #VALUE!、長さより大きければ ""」
    // （https://support.microsoft.com/office/mid-midb-functions-d5f9e25c-d7d6-472e-b568-4ecb12433028）
    spec(
      "MIDB",
      Unchecked,
      Native((args, ctx) => {
        check_argc(args, 3, 3)
        let s = text_arg(args, 0, ctx)
        let start = int_arg(args, 1, ctx)
        let n = int_arg(args, 2, ctx)
        if start < 1 || n < 0 {
          raise Fail(Value)
        }
        Scalar(Text(take_bytes(s, start - 1, n)))
      }),
    ),
    spec("FINDB", Unchecked, by_name("FINDB", impl_findb)),
    spec("SEARCHB", Unchecked, by_name("SEARCHB", impl_findb)),
    // 根拠: REPLACE と REPLACEB の文書
    // （https://support.microsoft.com/en-us/office/replace-replaceb-functions-8d799074-2425-4a8a-84bc-82472868878a）。
    // 前を start_num - 1 バイト、後ろを start_num + num_bytes バイト目から残す（切った 2 バイトの文字は take_bytes のとおり空白）
    spec(
      "REPLACEB",
      Unchecked,
      Native((args, ctx) => {
        check_argc(args, 4, 4)
        let s = text_arg(args, 0, ctx)
        let start = int_arg(args, 1, ctx)
        let count = int_arg(args, 2, ctx)
        let by = text_arg(args, 3, ctx)
        if start < 1 || count < 0 {
          raise Fail(Value)
        }
        let total = byte_length(s)
        let from = @cmp.minimum(start - 1, total)
        let to = @cmp.minimum(from + count, total)
        Scalar(
          Text(take_bytes(s, 0, from) + by + take_bytes(s, to, total - to)),
        )
      }),
    ),
  ]
}

///|
/// DBCS、JIS。
/// JIS は DBCS と同じ変換。根拠: 2 つの文書の説明と例が同じ（DBCS は上の asc-function の隣、JIS は
/// https://support.microsoft.com/en-us/excel/functions/jis-function 、2026-12-06 に読んだ）
fn impl_dbcs(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 1)
  Scalar(Text(dbcs_text(text_arg(args, 0, ctx))))
}

///|
/// LEFTB、RIGHTB。
/// 根拠: LEFT と LEFTB の文書「num_bytes を省くと 1。負なら #VALUE!」
/// （https://support.microsoft.com/en-us/office/left-leftb-functions-9203d2d2-7960-479b-84c6-1ea52b99640c）
fn impl_leftb(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let s = text_arg(args, 0, ctx)
  let n = to_int(opt_num(args, 1, 1.0, ctx))
  if n < 0 {
    raise Fail(Value)
  }
  let total = byte_length(s)
  let n = @cmp.minimum(n, total)
  Scalar(
    Text(
      if name == "LEFTB" {
        take_bytes(s, 0, n)
      } else {
        take_bytes(s, total - n, n)
      },
    ),
  )
}

///|
/// FINDB、SEARCHB。
fn impl_findb(name : String, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  fn_findb(name == "SEARCHB", args, ctx)
}

///|
/// FINDB と SEARCHB。FIND と SEARCH と同じに探し、位置と start_num をバイトで数える。
/// 根拠: FIND と FINDB の文書（https://support.microsoft.com/en-us/office/find-findb-functions-c7912941-af2a-4bdf-a553-d0d89b0a0628）、
/// SEARCH と SEARCHB の文書（https://support.microsoft.com/en-us/office/search-searchb-functions-9ab04538-0e55-4719-a72e-b6f54513b495）。
/// FIXME: start_num が 2 バイトの文字の 2 バイト目を指すときは、その文字から探す。実機で確かめていない
fn fn_findb(is_search : Bool, args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  let pattern = text_arg(args, 0, ctx)
  let within = text_arg(args, 1, ctx)
  let start = to_int(opt_num(args, 2, 1.0, ctx))
  if start < 1 || start > byte_length(within) {
    raise Fail(Value)
  }
  if pattern == "" {
    return num(start.to_double())
  }
  let from = byte_to_index(within, start)
  let found = if is_search {
    wildcard_search(pattern, within, from)
  } else {
    within[from:].find(pattern).map(k => from + k)
  }
  match found {
    Some(p) => num((byte_length(within[:p]) + 1).to_double())
    None => raise Fail(Value)
  }
}
