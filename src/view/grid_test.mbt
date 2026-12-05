///|
test "画面に送るシートの形" {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ bold: true, italic: false, color: None, })
  st.fills.push(Solid(Rgb(0xFF0000)))
  st.cell_formats.push({ num_fmt_id: 0, font_id: 1, fill_id: 2, }) // 1: 太字で赤
  st.cell_formats.push({ num_fmt_id: 0, font_id: 1, fill_id: 0, }) // 2: 太字だけ
  let s = @core.Sheet::new("S")
  let put = fn(a1 : String, v : @core.Value, style : Int32) {
    s
    .set(@core.CellRef::parse(a1).unwrap(), { value: v, formula: None, style, })
    .unwrap()
  }
  put("A1", Text("見出し"), 1)
  put("B2", Empty, 1) // 塗りだけのセルは出す
  put("C3", Empty, 2) // 塗りも値も無いセルは出さない
  put("B3", Number(1.5), 0)
  s
  .add_columns({
    min: 1,
    max: 2,
    width: Some(20.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .set_row_info(
    2,
    Some({
      height: Some(30.0),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.set_freeze(Some({ rows: 5, cols: 1, })).unwrap()
  let _ = wb.add_sheet(s)
  let j = @view.sheet_grid(wb, s, { theme: [], indexed: None, })
  let want : Json = {
    "name": "S",
    "rows": 5, // 固定した行が、セルのある最後の行より下まで
    "cols": 2,
    "default_row_height": 15,
    "default_col_width": null,
    "col_widths": [[1, 2, 20]],
    "row_heights": [[2, 30]],
    "freeze": [5, 1],
    "cells": [
      [0, 0, "見出し", "#FF0000", 1],
      [1, 1, "", "#FF0000", 1],
      [2, 1, "1.5", null, 0],
    ],
  }
  assert_eq(j, want)
}
