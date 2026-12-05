///|
/// 画面に送るシートの形。画面（web/）がこの JSON を読んで格子を描く。
/// - rows、cols: 描く範囲の行と列の数（セルのある最後の行と列まで。少なくとも固定した行と列まで）
/// - default_row_height: ポイント。default_col_width: 文字の幅を単位にした幅か null
/// - col_widths: [min, max, 幅]（列の番号は 0 から、両端を含む）。幅の無い列の情報は入れない
/// - row_heights: [行, 高さ（ポイント）]
/// - freeze: [行の数, 列の数]
/// - cells: [行, 列, 表示の文字, 塗りの #RRGGBB か null, 太字なら 1 で違えば 0]
///   値も式も無く塗りも無いセルは入れない。条件付き書式の塗りはまだ入れない
pub fn sheet_grid(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  colors : @core.ColorContext,
) -> Json {
  let st = wb.styles
  let cells : Array[Json] = []
  let mut last_row = -1
  let mut last_col = -1
  for p in sheet.cells() {
    let (at, cell) = p
    let text = match cell_view(wb, sheet, at) {
      Some(v) => v.text
      None => ""
    }
    let (fill, bold) = match st.cell_formats.get(cell.style) {
      Some(xf) => {
        let fill = match st.fills.get(xf.fill_id) {
          Some(Solid(c)) => c.to_hex(colors)
          _ => None
        }
        let bold = match st.fonts.get(xf.font_id) {
          Some(f) => f.bold
          None => false
        }
        (fill, bold)
      }
      None => (None, false)
    }
    if text == "" && fill is None {
      continue
    }
    if at.row > last_row {
      last_row = at.row
    }
    if at.col > last_col {
      last_col = at.col
    }
    cells.push([
      Json::number(at.row.to_double()),
      Json::number(at.col.to_double()),
      Json::string(text),
      match fill {
        Some(f) => Json::string(f)
        None => Json::null()
      },
      Json::number(if bold { 1.0 } else { 0.0 }),
    ])
  }
  let (frozen_rows, frozen_cols) = match sheet.freeze() {
    Some(f) => (f.rows, f.cols)
    None => (0, 0)
  }
  let rows = @cmp.maximum(last_row + 1, frozen_rows)
  let cols = @cmp.maximum(last_col + 1, frozen_cols)
  let col_widths : Array[Json] = []
  for c in sheet.columns() {
    match c.width {
      Some(w) =>
        col_widths.push([
          Json::number(c.min.to_double()),
          Json::number(c.max.to_double()),
          Json::number(w),
        ])
      None => ()
    }
  }
  let row_heights : Array[Json] = []
  for p in sheet.rows_with_info() {
    match p.1.height {
      Some(h) =>
        row_heights.push([Json::number(p.0.to_double()), Json::number(h)])
      None => ()
    }
  }
  {
    "name": Json::string(sheet.name()),
    "rows": Json::number(rows.to_double()),
    "cols": Json::number(cols.to_double()),
    "default_row_height": Json::number(sheet.default_row_height()),
    "default_col_width": match sheet.default_col_width() {
      Some(w) => Json::number(w)
      None => Json::null()
    },
    "col_widths": Json::array(col_widths),
    "row_heights": Json::array(row_heights),
    "freeze": [
      Json::number(frozen_rows.to_double()),
      Json::number(frozen_cols.to_double()),
    ],
    "cells": Json::array(cells),
  }
}
