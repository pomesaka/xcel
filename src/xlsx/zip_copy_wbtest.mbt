///|
/// zip の部品の (名前, 中身) を順に。
fn entries_of(bytes : Bytes) -> Array[(String, Bytes)] raise {
  let a = @zip.read_all(bytes)
  a.entries().iter().map(e => (e.name(), e.data().to_owned())).collect()
}

///|
/// 元の zip の部品の、書き換えた後の (名前, 中身) の期待。同じ名前は前のものだけに当てる。
fn expected_entries(
  before : Array[(String, Bytes)],
  changed : Map[String, Bytes?],
) -> Array[(String, Bytes)] {
  let out = []
  let seen : Map[String, Bool] = Map([])
  for e in before {
    let first = !seen.contains(e.0)
    seen.set(e.0, true)
    match (if first { changed.get(e.0) } else { None }) {
      Some(None) => ()
      Some(Some(data)) => out.push((e.0, data))
      None => out.push(e)
    }
  }
  out
}

///|
test "copy_zip: 書き換えと削除を当て、変えていない部品のローカルレコードは元のバイト列のまま写す" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-zip-copy-roundtrip-32b")
  for round in 0..<60 {
    let archive = @zip.Archive()
    let n = 1 + rng.int(limit=6)
    for i in 0..<n {
      // 同じ名前を混ぜる（read_all と Package::get は前のものを読む）
      let name = if rng.int(limit=5) == 0 { "dup" } else { "p\{i}" }
      let len = rng.int(limit=3000)
      let data = Bytes::makei(len, _ => (rng.int(limit=4) + 97).to_byte())
      archive.insert(
        name,
        data,
        compression=if rng.boolean() { Deflate } else { Store },
      )
    }
    if rng.boolean() {
      archive.set_comment(b"comment")
    }
    let bytes = @zip.write(archive)
    let before = entries_of(bytes)
    let changed : Map[String, Bytes?] = Map([])
    for e in before {
      match rng.int(limit=4) {
        0 => changed.set(e.0, Some(Bytes::make(rng.int(limit=500), b'z')))
        1 => changed.set(e.0, None)
        _ => ()
      }
    }
    guard copy_zip(bytes, changed) is Some(out) else {
      abort("copy_zip could not read round \{round}")
    }
    assert_eq(
      entries_of(out),
      expected_entries(before, changed),
      msg="round \{round}",
    )
    // 変えていない部品は、元のローカルレコードがそのまま入っている
    guard central_records(bytes) is Some((orig, _)) &&
      central_records(out) is Some((now, _)) else {
      abort("cannot read directories in round \{round}")
    }
    let mut k = 0
    let seen : Map[String, Bool] = Map([])
    for r in orig {
      let first = !seen.contains(r.name)
      seen.set(r.name, true)
      match (if first { changed.get(r.name) } else { None }) {
        Some(None) => continue
        Some(Some(_)) => ()
        None =>
          assert_eq(
            out[now[k].local_start:now[k].local_end],
            bytes[r.local_start:r.local_end],
            msg="round \{round} \{r.name}",
          )
      }
      k += 1
    }
    assert_eq(@zip.read_all(out).comment(), @zip.read_all(bytes).comment())
  }
}

///|
test "copy_zip: データ記述子の付いた部品も写す" {
  let bytes = descriptor_zip()
  guard central_records(bytes) is Some((records, _)) else {
    abort("copy_zip should read a zip with data descriptors")
  }
  assert_true((zip_u16(bytes, records[0].start + 8) & 0x8) != 0)
  guard copy_zip(bytes, Map([("b", Some(b"WORLD"))])) is Some(out) else {
    abort("copy_zip returned None")
  }
  assert_eq(entries_of(out), [("a", b"hello"), ("b", b"WORLD")])
}

///|
test "copy_zip: ZIP64 は読まずに None。Overlay は read_all の道で書く" {
  let buf = @buffer.Buffer()
  let w = @zip.Writer(v => buf.write_bytesview(v))
  // 大きさを渡さずに書くと、ZIP64 の欄を先に取る
  w.begin_entry("a")
  w.write(b"hello")
  w.end_entry()
  w.insert("b", b"world")
  w.finish()
  let bytes = buf.to_bytes()
  let changed : Map[String, Bytes?] = Map([("b", Some(b"WORLD"))])
  assert_true(copy_zip(bytes, changed) is None)
  let o = Overlay::new(Package::open(bytes))
  o.replace("b", b"WORLD")
  assert_eq(entries_of(o.to_bytes()), [("a", b"hello"), ("b", b"WORLD")])
}

///|
/// データ記述子の付いた部品 "a" と、ふつうの部品 "b" の zip。
fn descriptor_zip() -> Bytes raise {
  let buf = @buffer.Buffer()
  let w = @zip.Writer(v => buf.write_bytesview(v))
  // 大きさを先に渡して書くと、ローカルヘッダーの後ろにデータ記述子が付く
  w.begin_entry("a", size=5UL)
  w.write(b"hello")
  w.end_entry()
  w.insert("b", b"world")
  w.finish()
  buf.to_bytes()
}

///|
/// descriptor_zip から、データ記述子の署名（4 バイト）を外した zip。署名は任意なので、外しても正しい zip。
fn unsigned_descriptor_zip() -> Bytes raise {
  let bytes = descriptor_zip()
  guard central_records(bytes) is Some((records, end)) else {
    abort("cannot read descriptor_zip")
  }
  let sig = records[0].local_end - 16
  assert_true(has_sig(bytes, sig, SIG_DESCRIPTOR))
  let out = @buffer.Buffer()
  out.write_bytesview(bytes[:sig])
  out.write_bytesview(bytes[sig + 4:records[1].local_end])
  // 2 つ目の部品のローカルヘッダーの位置と、目次の位置が 4 バイト前へずれる
  for r in records {
    out.write_bytesview(bytes[r.start:r.start + 42])
    put_u32(out, if r.name == "a" { 0 } else { r.local_start - 4 })
    out.write_bytesview(bytes[r.start + 46:r.end])
  }
  out.write_bytesview(bytes[end:end + 16])
  put_u32(out, records[0].start - 4)
  out.write_bytesview(bytes[end + 20:])
  out.to_bytes()
}

///|
test "copy_zip: 署名の無いデータ記述子も写す" {
  let bytes = unsigned_descriptor_zip()
  assert_eq(entries_of(bytes), [("a", b"hello"), ("b", b"world")])
  guard copy_zip(bytes, Map([("b", Some(b"WORLD"))])) is Some(out) else {
    abort("copy_zip returned None")
  }
  assert_eq(entries_of(out), [("a", b"hello"), ("b", b"WORLD")])
}

///|
test "copy_zip: 同じ名前の部品は、前のものだけを書き換え、消す" {
  let archive = @zip.Archive()
  archive.insert("dup", b"1")
  archive.insert("x", b"x")
  archive.insert("dup", b"2")
  let bytes = @zip.write(archive)
  let cases : Array[(Bytes?, Array[(String, Bytes)])] = [
    (Some(b"X"), [("dup", b"X"), ("x", b"x"), ("dup", b"2")]),
    (None, [("x", b"x"), ("dup", b"2")]),
  ]
  for c in cases {
    guard copy_zip(bytes, Map([("dup", c.0)])) is Some(out) else {
      abort("copy_zip returned None")
    }
    assert_eq(entries_of(out), c.1)
  }
}

///|
test "copy_zip と Overlay: 元に無い部品は、書き換えれば断り、消すなら何もしない" {
  let archive = @zip.Archive()
  archive.insert("a", b"x")
  let plain = @zip.write(archive)
  // ZIP64 のブックは copy_zip が読まず、read_all の道で書く
  let buf = @buffer.Buffer()
  let w = @zip.Writer(v => buf.write_bytesview(v))
  w.begin_entry("a")
  w.write(b"x")
  w.end_entry()
  w.finish()
  let zip64 = buf.to_bytes()
  assert_true(copy_zip(zip64, Map([])) is None)
  for bytes in [plain, zip64] {
    let o = Overlay::new(Package::open(bytes))
    o.replace("new", b"y")
    let err = try {
      o.to_bytes() |> ignore
      None
    } catch {
      XlsxError(part~, message~) => Some((part, message))
    }
    assert_eq(err, Some(("new", "zip: adding a part is not supported")))
    let o = Overlay::new(Package::open(bytes))
    o.remove("missing")
    assert_eq(entries_of(o.to_bytes()), [("a", b"x")])
  }
}
