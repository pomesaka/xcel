///|
test "開くときに読まない 64KB を超える部品も、deflate と stored のどちらでも確かめて開ける" {
  for c in [("deflate", @zip.Compression::Deflate), ("stored", Store)] {
    let (label, compression) = c
    let archive = @zip.read_all(@testbook.build(@testbook.minimal_parts()))
    // 圧縮の効きにくい 200KB（xorshift の下位 8 ビット）
    let mut x = 2463534242U
    let big = Bytes::makei(200 * 1024, _ => {
      x = x ^ (x << 13)
      x = x ^ (x >> 17)
      x = x ^ (x << 5)
      x.to_byte()
    })
    archive.insert("xl/media/extra.bin", big, compression~)
    let bytes = @zip.write(archive)
    let book = @xlsx.Book::open(bytes)
    assert_eq(book.workbook.sheet_count(), 1, msg=label)
    // 保存でも、読まない部品を元のまま写す
    assert_eq(
      @zip.read_all(book.save())
      .get("xl/media/extra.bin")
      .map(v => v.to_owned()),
      Some(big),
      msg=label,
    )
  }
}
