///|
test "何も変えずに保存すると、元と同じバイト列" {
  let sample = @testbook.sample()
  assert_eq(@xlsx.Book::open(sample).save(), sample)
  // 無圧縮のエントリーと、解釈しない部品（マクロ）を含むブック
  let archive = @zip.Archive()
  for p in @testbook.minimal_parts() {
    archive.insert(p.0, @utf8.encode(p.1), compression=Store)
  }
  archive.insert("xl/vbaProject.bin", b"\x00\x01\x02\xFF", compression=Store)
  let bytes = @zip.write(archive)
  assert_eq(@xlsx.Book::open(bytes).save(), bytes)
}

///|
test "乱数の部品を足したブックも、保存すると元と同じ" {
  let rng = @random.Rand::chacha8(seed=b"xcel-xlsx-save-roundtrip-seed-32")
  for _ in 0..<50 {
    let archive = @zip.Archive()
    for p in @testbook.minimal_parts() {
      archive.insert(
        p.0,
        @utf8.encode(p.1),
        compression=if rng.boolean() { Deflate } else { Store },
      )
    }
    for i in 0..<rng.int(limit=4) {
      let len = rng.int(limit=200)
      let data = Bytes::makei(len, _ => rng.int(limit=256).to_byte())
      archive.insert(
        "custom/part\{i}.bin",
        data,
        compression=if rng.boolean() { Deflate } else { Store },
      )
    }
    let bytes = @zip.write(archive)
    assert_eq(@xlsx.Book::open(bytes).save(), bytes)
  }
}

///|
test "開くときに読まない部品が壊れていれば、保存を待たずに開くときに断る" {
  let archive = @zip.Archive()
  for p in @testbook.minimal_parts() {
    archive.insert(p.0, @utf8.encode(p.1), compression=Store)
  }
  archive.insert(
    "xl/vbaProject.bin",
    Bytes::make(100, b'\x01'),
    compression=Store,
  )
  let bytes = @zip.write(archive)
  assert_true(
    try {
      @xlsx.Book::open(bytes) |> ignore
      true
    } catch {
      _ => false
    },
  )
  // 無圧縮で置いた中身（0x01 が 100 個）の 1 バイトを変え、CRC を合わなくする
  let b = FixedArray::makei(bytes.length(), i => bytes[i])
  let mut run = 0
  for i in 0..<b.length() {
    run = if b[i] == b'\x01' { run + 1 } else { 0 }
    if run == 50 {
      b[i] = b'\x02'
      break
    }
  }
  assert_true(
    try {
      @xlsx.Book::open(Bytes::from_array(b[:])) |> ignore
      false
    } catch {
      _ => true
    },
  )
}
