///|
/// 出来事の種類と名前と中身、位置、返した後の depth。中身は返したときのバイト列を、全部を読み終えてから綴る。
/// 塊を受け取った後も、前に返した出来事のバイト列が同じに読めることを確かめるため。
fn event_record(
  ev : @xml.Event,
  r : @xml.Reader,
) -> (@xml.Event, Int32, Int32, Int32) {
  (ev, r.event_start(), r.event_end(), r.depth())
}

///|
fn event_text(ev : @xml.Event) -> String {
  match ev {
    Decl(b) => "decl " + @xml.utf8_string(b)
    StartTag(t) =>
      "start " +
      @xml.utf8_string(t.name) +
      "|" +
      @xml.utf8_string(t.attr_text) +
      "|" +
      @xml.utf8_string(t.tail) +
      (if t.self_closing { "/" } else { "" })
    EndTag(name~, tail~) =>
      "end " + @xml.utf8_string(name) + "|" + @xml.utf8_string(tail)
    Text(b) => "text " + @xml.utf8_string(b)
    CData(b) => "cdata " + @xml.utf8_string(b)
    Comment(b) => "comment " + @xml.utf8_string(b)
    Pi(target~, rest~) =>
      "pi " + @xml.utf8_string(target) + "|" + @xml.utf8_string(rest)
    Doctype(b) => "doctype " + @xml.utf8_string(b)
  }
}

///|
/// 文書を読んだ出来事の並びと、断った位置。size が 0 なら丸ごと、ほかは size バイトずつの塊で読む。
fn read_events(bytes : Bytes, size : Int32) -> (Array[String], Int32?) {
  let records = []
  let r = if size == 0 { @xml.Reader(bytes) } else { @xml.Reader::streaming() }
  let mut fed = 0
  let mut error = None
  while true {
    let step = r.step() catch {
      XmlError(offset~, ..) => {
        error = Some(offset)
        break
      }
    }
    match step {
      Ev(ev) => records.push(event_record(ev, r))
      End => break
      NeedMore => {
        let end = if fed + size < bytes.length() {
          fed + size
        } else {
          bytes.length()
        }
        r.feed(bytes[fed:end], last=end == bytes.length())
        fed = end
      }
    }
  }
  let out : Array[String] = []
  for x in records {
    let (ev, start, end, depth) = x
    out.push(event_text(ev) + " @\{start}-\{end} d\{depth}")
  }
  (out, error)
}

///|
let chunk_sizes : Array[Int32] = [1, 2, 3, 5, 64]

///|
test "塊に分けて読んでも、出来事、位置、depth は丸ごと読んだときと同じ" {
  let docs = roundtrip_cases.copy()
  let rng = @random.Rand::chacha8(seed=b"xcel-xml-streaming-seed-32-byte.")
  for _ in 0..<200 {
    docs.push(gen_document(rng))
  }
  for src in docs {
    let bytes = @utf8.encode(src)
    let whole = read_events(bytes, 0)
    assert_true(whole.1 is None, msg=src)
    for size in chunk_sizes {
      assert_eq(read_events(bytes, size), whole, msg="\{size}: \{src}")
    }
  }
}

///|
test "塊に分けて読んでも、整形式でないものは同じ位置で断る" {
  // 誤りの後ろに続きがあると、誤りの出来事を最後の塊より前に読む（読み手は状態を戻して続きを待つ）
  let cases = malformed_cases.copy()
  cases.push(("<a><b></a><c/>      ", 6))
  cases.push(("<a></b><c/>        ", 3))
  cases.push(("<a><!DOCTYPE b><c/>   ", 3))
  for c in cases {
    let (src, offset) = c
    let bytes = @utf8.encode(src)
    for size in chunk_sizes {
      assert_eq(read_events(bytes, size).1, Some(offset), msg="\{size}: \{src}")
    }
  }
}

///|
test "keep で残した位置から先は、塊を受け取った後も view で切り出せる" {
  let src = "<r><a x=\"1\"><b/>t</a><c/></r>"
  let bytes = @utf8.encode(src)
  for size in chunk_sizes {
    let r = @xml.Reader::streaming()
    let mut fed = 0
    let mut start = -1
    let mut got = ""
    while true {
      match r.step() {
        Ev(StartTag(t)) if t.name == b"a" => {
          start = r.event_start()
          r.keep(Some(start))
        }
        Ev(EndTag(name~, ..)) if name == b"a" => {
          got = @xml.utf8_string(r.view(start, r.event_end()))
          r.keep(None)
        }
        Ev(_) => ()
        End => break
        NeedMore => {
          let end = if fed + size < bytes.length() {
            fed + size
          } else {
            bytes.length()
          }
          r.feed(bytes[fed:end], last=end == bytes.length())
          fed = end
        }
      }
    }
    assert_eq(got, "<a x=\"1\"><b/>t</a>", msg="\{size}")
  }
}

///|
test "最後の塊を受け取る前に next を呼ぶと、塊が要ると断る" {
  let r = @xml.Reader::streaming()
  r.feed(b"<a>", last=false)
  assert_true(r.next() is Some(StartTag(_)))
  assert_true(error_offset(() => r.next() |> ignore) is Some(3))
}
