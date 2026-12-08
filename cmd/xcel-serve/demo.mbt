///|
/// 試作用のブック。WBS に似せて、左に見出しとタスクの列、右に日ごとのガントの塗りを置く。
/// 列の幅、行の高さ、固定した行と列も入れる。ガントの塗りは条件付き書式で付け（画面がブックを再計算して描く道筋を通す）、
/// 10 行ごとに進捗の列へ長いメモを置く（右の空いたセルへのはみ出し）。
/// XCEL_DEMO_DENSE=1 なら、全部のセルに文字を入れ、塗りはセルの書式で付ける（いちばん重い場合）。
fn demo_book(rows : Int32, cols : Int32) -> @core.Workbook {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ bold: true, italic: false, color: None, })
  st.fills.push(Solid(Rgb(0xDDEBF7)))
  st.fills.push(Solid(Theme(4, 0.4)))
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=1, fill_id=2),
  ) // 1: 見出し
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=0, font_id=0, fill_id=3),
  ) // 2: ガントの塗り
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=14, font_id=0, fill_id=0),
  ) // 3: 日付
  st.set_num_fmt(164, "d")
  st.cell_formats.push(
    @core.CellFormat::new(num_fmt_id=164, font_id=1, fill_id=2),
  ) // 4: 日ごとの列の見出し
  let s = @core.SheetDraft::new("WBS")
  let dense = @env.get_env_var("XCEL_DEMO_DENSE") == Some("1")
  let set = fn(r : Int32, c : Int32, v : @core.Value, style : Int32) {
    s.set({ row: r, col: c, }, @core.Cell::new(v, style~)).unwrap()
  }
  let heads = ["No", "タスク", "担当", "開始", "終了", "進捗"]
  for c, h in heads {
    set(0, c, Text(h), 1)
  }
  for c in heads.length()..<cols {
    set(0, c, Number((45292 + c - heads.length()).to_double()), 4)
  }
  for r in 1..<rows {
    let start = r * 7 % (cols - heads.length() - 10)
    set(r, 0, Number(r.to_double()), 0)
    set(
      r,
      1,
      Text((if r % 5 == 0 { "" } else { "\u{3000}" }) + "タスク \{r}"),
      0,
    )
    set(r, 2, Text("担当\{r % 9}"), 0)
    set(r, 3, Number((45292 + start).to_double()), 3)
    set(r, 4, Number((45292 + start + 8).to_double()), 3)
    if r % 10 == 3 {
      set(
        r,
        5,
        Text(
          "進捗の代わりに長いメモ \{r}（右の空いたセルへはみ出す）",
        ),
        0,
      )
    } else {
      set(r, 5, Number((r % 100).to_double() / 100.0), 0)
    }
    for c in heads.length()..<cols {
      let d = c - heads.length()
      if dense {
        set(
          r,
          c,
          Text("R\{r}C\{c}"),
          if d >= start && d < start + 8 {
            2
          } else {
            0
          },
        )
      }
    }
  }
  s
  .add_columns({
    min: 0,
    max: 0,
    width: Some(5.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .add_columns({
    min: 1,
    max: 1,
    width: Some(28.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .add_columns({
    min: 3,
    max: 4,
    width: Some(10.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .add_columns({
    min: 6,
    max: cols - 1,
    width: Some(4.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .set_row_info(
    0,
    Some({
      height: Some(Custom(30.0)),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.sheet().set_freeze(Some({ rows: 1, cols: 2, })).unwrap()
  if !dense {
    st.dxfs.push({
      num_fmt: None,
      bold: None,
      italic: None,
      font_color: None,
      fill: Some(Solid(Theme(4, 0.4))),
    })
    s
    .sheet()
    .add_conditional_format({
      ranges: [
        {
          start: { row: 1, col: heads.length(), },
          end: { row: rows - 1, col: cols - 1, },
        },
      ],
      rules: [
        {
          kind: Expression("AND(G$1>=$D2,G$1<$E2)"),
          priority: 1,
          stop_if_true: false,
          dxf: Some(0),
        },
      ],
    })
    .unwrap()
  }
  let _ = wb.add_sheet(s)
  wb
}
