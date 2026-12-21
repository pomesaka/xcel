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

///|
/// 塊を 2 行 × 2 列にしたシートの形。lookback は塊の列の数（2 列）。
fn small_chunk_view(
  freeze~ : @core.Freeze? = None,
  merges~ : Array[@core.Range] = [],
) -> SheetView {
  SheetView::of_shape({
    ..blank_shape(),
    rows: 20,
    cols: 20,
    chunk: (2, 2),
    freeze,
    merges,
  })
}

///|
test "chunks_for: 範囲を描くのに要る塊" {
  let merge = fn(a : String) { @core.Range::parse(a).unwrap() }
  let cases : Array[
    (
      String,
      SheetView,
      (Int32, Int32, Int32, Int32, Int32),
      Array[(Int32, Int32)],
    ),
  ] = [
    (
      "1 塊に収まる（左は列 0 より左へ広げない）",
      small_chunk_view(),
      (0, 2, 0, 2, 0),
      [(0, 0)],
    ),
    (
      "塊の境をまたぐ",
      small_chunk_view(),
      (1, 3, 0, 2, 0),
      [(0, 0), (1, 0)],
    ),
    (
      "左の塊の文字のため lookback の分だけ左へ広げる",
      small_chunk_view(),
      (0, 2, 4, 6, 0),
      [(0, 1), (0, 2)],
    ),
    (
      "cmin（画面では固定した列の右端）より左へは広げない",
      small_chunk_view(freeze=Some({ rows: 0, cols: 4, })),
      (0, 2, 4, 6, 4),
      [(0, 2)],
    ),
    (
      "固定した列の中の範囲",
      small_chunk_view(freeze=Some({ rows: 0, cols: 4, })),
      (0, 2, 0, 2, 0),
      [(0, 0)],
    ),
    (
      "範囲の外に左上がある結合の塊",
      small_chunk_view(merges=[merge("A1:F6")]),
      (4, 6, 0, 2, 0),
      [(2, 0), (0, 0)],
    ),
    (
      "範囲にかからない結合の塊は入れない",
      small_chunk_view(merges=[merge("A1:B2")]),
      (4, 6, 0, 2, 0),
      [(2, 0)],
    ),
    ("空の範囲", small_chunk_view(), (3, 3, 0, 2, 0), []),
    (
      "結合のある空の範囲",
      small_chunk_view(merges=[merge("A1:F6")]),
      (3, 3, 0, 2, 0),
      [],
    ),
    (
      "結合の最後の行が範囲の最初の行",
      small_chunk_view(merges=[merge("A1:A5")]),
      (4, 6, 0, 2, 0),
      [(2, 0), (0, 0)],
    ),
    (
      "範囲のすぐ下から始まる結合は入れない",
      small_chunk_view(merges=[merge("A7:A8")]),
      (4, 6, 0, 2, 0),
      [(2, 0)],
    ),
    (
      "範囲のすぐ右から始まる結合は入れない",
      small_chunk_view(merges=[merge("C1:D1")]),
      (0, 2, 0, 2, 0),
      [(0, 0)],
    ),
    (
      "結合の左上が範囲の塊にあれば重ねない",
      small_chunk_view(merges=[merge("A5:A6")]),
      (4, 6, 0, 2, 0),
      [(2, 0)],
    ),
  ]
  for c in cases {
    let (name, sv, (r0, r1, c0, c1, cmin), want) = c
    assert_eq(chunks_for(sv, r0, r1, c0, c1, cmin), want, msg=name)
  }
}

///|
test "chunks_for: 範囲のどのセルも返した塊のどれかに入る" {
  let rand = @random.Rand()
  let sv = small_chunk_view()
  for _ in 0..<200 {
    let r0 = rand.int(limit=19)
    let c0 = rand.int(limit=19)
    let r1 = r0 + 1 + rand.int(limit=20 - r0)
    let c1 = c0 + 1 + rand.int(limit=20 - c0)
    let got = chunks_for(sv, r0, r1, c0, c1, 0)
    for r in r0..<r1 {
      for c in c0..<c1 {
        assert_true(
          got.contains((r / 2, c / 2)),
          msg="\{r},\{c} in \{r0},\{r1},\{c0},\{c1}",
        )
      }
    }
  }
}
