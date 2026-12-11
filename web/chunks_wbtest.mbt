///|
/// 塊 (cr, cc) の左上のセルに文字 t を持つ塊を入れる。
fn put_marked(sv : SheetView, cr : Int32, cc : Int32, t : String) -> Unit {
  sv.put_chunk(
    cr,
    cc,
    Json::object({
      "xfs": { "0": [null, null, 0, null] },
      "cells": Json::array([
        Json::array([
          Json::number((cr * sv.chunk_rows).to_double()),
          Json::number((cc * sv.chunk_cols).to_double()),
          Json::string(t),
          Json::number(0.0),
          Json::number(0.0),
        ]),
      ]),
    }),
  )
}

///|
test "evict_chunks: 上限を超えた分だけ、見える範囲の外の古い塊とそのセルを捨てる" {
  let sv = SheetView::of_shape({
    ..blank_shape(),
    rows: 100000,
    cols: 100,
    chunk: (2, 2),
  })
  // chunk_cap + 3 個の塊を、行の塊の番号の順に、描画 i で最後に見えたとして入れる
  let n = chunk_cap + 3
  for i in 0..<n {
    put_marked(sv, i, 0, "c\{i}")
    sv.used.set(chunk_key(i, 0), i + 1)
  }
  // 今の描画で、最も古い塊 0 が見える範囲に入った。取りにいっている塊 n は捨てない
  sv.tick = n + 1
  sv.used.set(chunk_key(0, 0), sv.tick)
  sv.chunks.set(chunk_key(n, 0), false)
  sv.evict_chunks()
  let has = (i : Int32) => sv.chunks.contains(chunk_key(i, 0))
  let text = (i : Int32) => sv.cell(i * 2, 0).map(d => d.text)
  // 4 個多いので、0 を除く古い順に 1、2、3、4 を捨てる
  assert_eq(sv.chunks.length(), chunk_cap)
  for i in 1..<=4 {
    assert_false(has(i), msg="\{i}")
    assert_eq(text(i), None, msg="\{i}")
  }
  assert_true(has(0))
  assert_eq(text(0), Some("c0"))
  assert_true(has(5))
  assert_eq(text(5), Some("c5"))
  assert_true(has(n))
  // 上限より少なければ捨てない
  sv.evict_chunks()
  assert_eq(sv.chunks.length(), chunk_cap)
}

///|
test "chunk_of_key: chunk_key の逆" {
  for k in [(0, 0), (3, 511), (2047, 7)] {
    assert_eq(chunk_of_key(chunk_key(k.0, k.1)), k)
  }
}
