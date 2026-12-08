///|
test "used_range: 値も式も書式も無くメモだけのセルは数えない" {
  let s = @core.SheetDraft::new("S")
  let memo : @core.Note = Memo({ author: "x", at: None, text: "n", })
  s.set({ row: 1, col: 1, }, @core.Cell::new(Number(1.0))).unwrap()
  s.set({ row: 9, col: 9, }, @core.Cell::new(Empty, note=memo)).unwrap()
  s.set({ row: 1, col: 5, }, @core.Cell::new(Empty, note=memo)).unwrap()
  assert_eq(s.sheet().used_range(), Some(@core.Range::parse("B2").unwrap()))
}
