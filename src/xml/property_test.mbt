///|
/// 乱数で選ぶ部品。どれも整形式になるように組み合わせる。
let spaces : Array[String] = [" ", "  ", "\n", "\r\n\t"]

///|
let names : Array[String] = ["a", "c", "x:row", "x14ac:dy", "_n.1-b"]

///|
let text_pieces : Array[String] = [
  "t", " ", "\r\n", "&amp;", "&lt;", "&#10;", "&#x1F600;", "😀", "日本", "\t",
  "]]", ">", "\"'",
]

///|
let value_chars : Array[String] = [
  "a", "'", "\"", "&", "<", ">", "\t", "\n", "\r", "]]>", "😀", "あ", " ",
]

///|
fn[T] pick(rng : @random.Rand, xs : Array[T]) -> T {
  xs[rng.int(limit=xs.length())]
}

///|
fn gen_element(rng : @random.Rand, buf : StringBuilder, depth : Int32) -> Unit {
  let name = pick(rng, names)
  buf.write_string("<" + name)
  let used : Array[String] = []
  for _ in 0..<rng.int(limit=3) {
    let attr = pick(rng, names)
    if used.contains(attr) {
      continue
    }
    used.push(attr)
    let q = if rng.boolean() { "\"" } else { "'" }
    let eq = if rng.int(limit=4) == 0 { " = " } else { "=" }
    let value = StringBuilder()
    for _ in 0..<rng.int(limit=3) {
      let p = pick(rng, text_pieces)
      // 引用符と同じ文字と > の無い値にする（> は属性では書いてよいが、ここでは使わない）
      value.write_string(
        if p == "\"'" {
          if q == "\"" {
            "'"
          } else {
            "\""
          }
        } else {
          p
        },
      )
    }
    buf.write_string(pick(rng, spaces) + attr + eq + q + value.to_string() + q)
  }
  if rng.boolean() {
    buf.write_string(pick(rng, spaces))
  }
  if depth > 3 || rng.int(limit=3) == 0 {
    buf.write_string("/>")
    return
  }
  buf.write_char('>')
  for _ in 0..<rng.int(limit=4) {
    match rng.int(limit=6) {
      0 | 1 => gen_element(rng, buf, depth + 1)
      2 => buf.write_string(pick(rng, text_pieces).replace(old="]]", new="]x"))
      3 =>
        buf.write_string(
          "<![CDATA[<&" +
          pick(rng, value_chars).replace(old="]]>", new="") +
          "]]>",
        )
      4 =>
        buf.write_string(
          "<!--" + pick(rng, text_pieces).replace(old="-", new="") + "-->",
        )
      _ => buf.write_string("<?pi" + pick(rng, spaces) + "d?>")
    }
  }
  buf.write_string("</" + name)
  if rng.boolean() {
    buf.write_string(pick(rng, spaces))
  }
  buf.write_char('>')
}

///|
fn gen_document(rng : @random.Rand) -> String {
  let buf = StringBuilder()
  if rng.boolean() {
    buf.write_string(
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>" + pick(rng, spaces),
    )
  }
  gen_element(rng, buf, 0)
  if rng.boolean() {
    buf.write_string(pick(rng, spaces))
  }
  buf.to_string()
}

///|
test "乱数の文書: 書き戻しが一致し、Reader の範囲がつながり、depth が 0 に戻る" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xml-roundtrip-seed-32-bytes")
  for _ in 0..<500 {
    let src = gen_document(rng)
    assert_eq(@xml.parse(src).to_string(), src, msg=src)
    let bytes = @utf8.encode(src)
    assert_eq(@xml.parse_bytes(bytes).to_bytes(), bytes)
    let r = @xml.Reader(src)
    let buf = StringBuilder()
    while r.next() is Some(_) {
      buf.write_view(src.unsafe_view(start=r.event_start(), end=r.event_end()))
    }
    assert_eq(buf.to_string(), src)
    assert_eq(r.depth(), 0)
  }
}

///|
test "乱数の値: set_attr と Text::set で書いた値は、読み戻すと同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xml-values-seed-32-bytes-..")
  for _ in 0..<300 {
    let buf = StringBuilder()
    for _ in 0..<rng.int(limit=6) {
      buf.write_string(pick(rng, value_chars))
    }
    let value = buf.to_string()
    let doc = @xml.parse("<a d=\"1\" s='2'>x</a>")
    let root = doc.root()
    root.set_attr("d", value)
    root.set_attr("s", value)
    root.set_attr("n", value)
    guard root.children[0] is Text(t) else { fail("expected text") }
    t.set(value)
    let back = @xml.parse(doc.to_string()).root()
    assert_eq(back.attr("d"), Some(value))
    assert_eq(back.attr("s"), Some(value))
    assert_eq(back.attr("n"), Some(value))
    assert_eq(back.text(), value)
  }
}
