///|
test "rename_draft は、打っている式を列の名前の変更に合わせて直し、読めないのに前の名前を含むときは直せないとする" {
  let renamed : Array[@view.TableRename] = [
    {
      sheet: "S",
      table: "Sales",
      range: @core.Range::parse("A1:B5").unwrap(),
      from: "b",
      to: "c",
    },
  ]
  // (打っている文字, 打っているセル, 期待)
  let cases : Array[(String, String, DraftRename)] = [
    ("=SUM(Sales[b])", "D1", Rewritten("=SUM(Sales[c])")),
    ("=SUM(Sales[a])", "D1", Same),
    ("abc", "D1", Same),
    // 表の中のセルでは、名前を省いた参照もこの表を指す。直した綴りはファイルの形（[@c] でなく [[#This Row],[c]]）
    ("=[@b]*2", "A2", Rewritten("=[[#This Row],[c]]*2")),
    ("=[@b]*2", "D2", Same),
    ("=SUM(Sales[b]", "D1", Unreadable(["Sales[b]→c"])),
    ("=SUM(Sales[a]", "D1", Same),
  ]
  for c in cases {
    assert_eq(
      rename_draft(c.0, renamed, "S", @core.CellRef::parse(c.1).unwrap()),
      c.2,
      msg=c.0 + " @" + c.1,
    )
  }
}

///|
test "read_renamed は event の renamed を読み、形の合わない件を飛ばす" {
  let j : Json = {
    "renamed": [
      {
        "sheet": "S",
        "table": "Sales",
        "range": "A1:B5",
        "from": "b",
        "to": "c",
      },
      { "sheet": "S", "table": "Sales", "range": "?", "from": "b", "to": "c" },
    ],
  }
  assert_eq(read_renamed(j).map(r => (r.table, r.from, r.to)), [
    ("Sales", "b", "c"),
  ])
  assert_eq(read_renamed({ "version": 1 }).length(), 0)
}
