///|
test "Package::get は、read_all と同じバイト列を返す。最初の配列が小さくても伸ばして読む" {
  let archive = @zip.Archive()
  let big = Bytes::makei(5000, i => (i % 7).to_byte())
  archive.insert("empty", b"", compression=Store)
  archive.insert("one", b"x", compression=Deflate)
  archive.insert("big-deflate", big, compression=Deflate)
  archive.insert("big-store", big, compression=Store)
  archive.insert("same", b"first", compression=Store)
  archive.insert("same", b"second", compression=Store)
  let bytes = @zip.write(archive)
  let pkg = Package::open(bytes)
  for first_limit in [0L, 1L, 3L, FIRST_OUTPUT_LIMIT] {
    for name in ["empty", "one", "big-deflate", "big-store", "same"] {
      let got = pkg.get(name, first_limit~).map(v => v.to_owned())
      assert_eq(
        got,
        archive.get(name).map(v => v.to_owned()),
        msg="\{name} first_limit=\{first_limit}",
      )
    }
  }
  assert_eq(pkg.get("missing"), None)
}

///|
test "Overlay: 何も変えなければ元のバイト列、変えた部品は書き換えた中身を読む" {
  let archive = @zip.Archive()
  archive.insert("a", b"aa")
  archive.insert("b", b"bb")
  let bytes = @zip.write(archive)
  let o = Overlay::new(Package::open(bytes))
  assert_eq(o.to_bytes(), bytes)
  o.replace("a", b"AA")
  o.remove("b")
  assert_eq(part_bytes(o, "a").map(v => v.to_owned()), Some(b"AA"))
  assert_eq(part_bytes(o, "b"), None)
  let out = @zip.read_all(o.to_bytes())
  assert_eq(out.get("a").map(v => v.to_owned()), Some(b"AA"))
  assert_eq(out.get("b"), None)
}

///|
/// 目次（central directory）で name の項目が始まる位置。
fn central_record(bytes : Bytes, name : String) -> Int32 {
  let n = @utf8.encode(name)
  for i in 0..<(bytes.length() - 46) {
    if bytes[i] == 0x50 &&
      bytes[i + 1] == 0x4b &&
      bytes[i + 2] == 0x01 &&
      bytes[i + 3] == 0x02 {
      let len = bytes[i + 28].to_int() + bytes[i + 29].to_int() * 256
      if len == n.length() && bytes[i + 46:i + 46 + len] == n[:] {
        return i
      }
    }
  }
  abort("no central record for \{name}")
}

///|
/// 無圧縮の 1 つの部品 "p"（中身は 5000 バイト）を持つ zip と、その中身の始まりの位置。
fn stored_zip() -> (Bytes, Int32) raise {
  let archive = @zip.Archive()
  archive.insert("p", Bytes::make(5000, b'a'), compression=Store)
  let bytes = @zip.write(archive)
  // ローカルヘッダー（30 バイト）と名前（1 バイト）の後ろが中身
  (bytes, 31)
}

///|
test "Package::get と chunks_at は、目次と食い違う部品を断る（回り続けず、壊れた中身を返さない）" {
  let cases : Array[(String, (FixedArray[Byte]) -> Unit raise)] = [
    (
      "目次の展開後の大きさが実際より小さい",
      b => {
        let (bytes, _) = stored_zip()
        let at = central_record(bytes, "p") + 24
        b[at] = 100
        b[at + 1] = 0
      },
    ),
    (
      "目次の展開後の大きさが実際より大きい",
      b => {
        let (bytes, _) = stored_zip()
        let at = central_record(bytes, "p") + 24
        b[at] = 0x88
        b[at + 1] = 0x14
      },
    ),
    (
      "中身が壊れていて CRC が合わない",
      b => {
        let (_, data) = stored_zip()
        b[data + 10] = b'b'
      },
    ),
  ]
  for c in cases {
    let (bytes, _) = stored_zip()
    let b = FixedArray::makei(bytes.length(), i => bytes[i])
    (c.1)(b)
    let broken = Bytes::from_array(b[:])
    let result = try Package::open(broken).get("p", first_limit=0L) catch {
      _ => None
    } noraise {
      v => Some(v)
    }
    assert_true(result is None, msg=c.0)
    // 開くときにシートを読む道（chunks_at）も、最後の塊までに断る
    let chunked = try {
      let c = Package::open(broken, chunk_bytes=7).chunks_at("p", 0)
      while !(c.next)().1 {

      }
    } catch {
      _ => false
    } noraise {
      _ => true
    }
    assert_false(chunked, msg="chunks: \{c.0}")
  }
}

///|
test "inflate は、書く先が空のまま続けさせる grow を、回らずに断る" {
  let archive = @zip.Archive()
  archive.insert("big", Bytes::make(1000, b'a'), compression=Store)
  let pkg = Package::open(@zip.write(archive))
  let got = try {
    pkg.inflate("big", 0, FixedArray::make(10, b'\x00'), (out, pos) => {
      (out, pos)
    })
    |> ignore
    "展開した"
  } catch {
    e => "\{e}"
  }
  assert_true(got.contains("no room to inflate into"), msg=got)
}
