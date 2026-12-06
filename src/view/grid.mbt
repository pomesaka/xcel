///|
/// 画面が一度に取りにいくセルの塊の大きさ（行、列）。画面はこの値を sheet_layout の chunk から読む。
/// WHY 塊にする: 1,200 行 × 700 列のシートを一度に JSON にすると、サーバーが数十 MB の文字列を作り、
/// 画面は全部を読み終えるまで描けない。見える範囲（だいたい 40 行 × 30 列）が 1〜4 個の塊に収まる大きさにした。
pub const CHUNK_ROWS : Int32 = 64

///|
pub const CHUNK_COLS : Int32 = 32

///|
/// 横の揃え。
#derive(Eq, Debug)
pub(all) enum Align {
  Left
  Right
  Center
}

///|
/// 画面に描く横の揃え。書式の揃えが標準なら値の型で決める（general_align）。
/// 描き分けない揃えは近いものにする。中央（選択範囲内）は中央、両端揃え、均等割り付け、繰り返しは左。
/// FIXME: 選択範囲内で中央は、右の空いたセルにまたがって中央に置く。今はそのセルの中だけで中央
pub fn cell_align(h : @core.HAlign, v : @core.Value) -> Align {
  match h {
    General => general_align(v)
    Left | Fill | Justify | Distributed => Left
    Center | CenterContinuous => Center
    Right => Right
  }
}

///|
/// Excel の「標準」の横の揃え。値の型で決める。数（日付も数）は右、文字は左、真偽値とエラー値は中央。
/// 式のセルは、計算した値の型で決まる。
pub fn general_align(v : @core.Value) -> Align {
  match v {
    Number(_) => Right
    Bool(_) | Error(_) => Center
    Text(_) | Empty => Left
  }
}

///|
/// 画面に送るシートの形。セルの中身は含めず、grid_chunk で塊ごとに取る。
/// - rows、cols: 描く範囲の行と列の数（値か書式を持つセルと結合の最後まで。少なくとも固定した行と列まで）
/// - default_row_height: ポイント。default_col_width: 文字の幅を単位にした幅か null
/// - col_widths: [min, max, 幅]（列の番号は 0 から、両端を含む）。幅の無い列の情報は入れない
/// - row_heights: [行, 高さ（ポイント）]
/// - hidden_rows: [行, ...]。hidden_cols: [[min, max], ...]
/// - freeze: [行の数, 列の数]
/// - merges: [[r0, c0, r1, c1], ...]（両端を含む）
/// - filter: オートフィルター（filter_to_json の形。kept の列の xml は入れない）か null。画面が見出しの ▼ と条件を出す
/// - chunk: [CHUNK_ROWS, CHUNK_COLS]
pub fn sheet_layout(sheet : @core.Sheet) -> Json {
  let mut last_row = -1
  let mut last_col = -1
  match sheet.used_range() {
    Some(r) => {
      last_row = r.end.row
      last_col = r.end.col
    }
    None => ()
  }
  let merges : Array[Json] = []
  for m in sheet.merges() {
    last_row = @cmp.maximum(last_row, m.end.row)
    last_col = @cmp.maximum(last_col, m.end.col)
    merges.push([
      Json::number(m.start.row.to_double()),
      Json::number(m.start.col.to_double()),
      Json::number(m.end.row.to_double()),
      Json::number(m.end.col.to_double()),
    ])
  }
  let (frozen_rows, frozen_cols) = match sheet.freeze() {
    Some(f) => (f.rows, f.cols)
    None => (0, 0)
  }
  let col_widths : Array[Json] = []
  let hidden_cols : Array[Json] = []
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
    if c.hidden {
      hidden_cols.push([
        Json::number(c.min.to_double()),
        Json::number(c.max.to_double()),
      ])
    }
  }
  let row_heights : Array[Json] = []
  let hidden_rows : Array[Json] = []
  for p in sheet.rows_with_info() {
    match p.1.height {
      Some(h) =>
        row_heights.push([
          Json::number(p.0.to_double()),
          Json::number(h.points()),
        ])
      None => ()
    }
    if p.1.hidden {
      hidden_rows.push(Json::number(p.0.to_double()))
    }
  }
  {
    "name": Json::string(sheet.name()),
    "rows": Json::number(@cmp.maximum(last_row + 1, frozen_rows).to_double()),
    "cols": Json::number(@cmp.maximum(last_col + 1, frozen_cols).to_double()),
    "default_row_height": Json::number(sheet.default_row_height()),
    "default_col_width": match sheet.default_col_width() {
      Some(w) => Json::number(w)
      None => Json::null()
    },
    "col_widths": Json::array(col_widths),
    "row_heights": Json::array(row_heights),
    "hidden_rows": Json::array(hidden_rows),
    "hidden_cols": Json::array(hidden_cols),
    "freeze": [
      Json::number(frozen_rows.to_double()),
      Json::number(frozen_cols.to_double()),
    ],
    "merges": Json::array(merges),
    "filter": match sheet.auto_filter() {
      Some(f) => filter_to_json(f)
      None => Json::null()
    },
    "chunk": [
      Json::number(CHUNK_ROWS.to_double()),
      Json::number(CHUNK_COLS.to_double()),
    ],
  }
}

///|
/// grid_chunk の flags のビット。
pub const FLAG_BOLD : Int32 = 1

///|
pub const FLAG_ITALIC : Int32 = 2

///|
/// 横の揃えは 2 ビット目から 2 ビット（0 左、1 右、2 中央）。
pub const FLAG_ALIGN_SHIFT : Int32 = 2

///|
/// 値が数。幅に収まらないとき、Excel と同じく ### で埋める。
pub const FLAG_NUMBER : Int32 = 16

///|
/// 折り返す（xf の wrapText）。画面は列の幅で折り返して描く。
pub const FLAG_WRAP : Int32 = 32

///|
/// xlsx のメモかスレッドのコメントがあるセル（Cell::note）。画面は右上に三角を描く。
pub const FLAG_NOTE : Int32 = 64

///|
/// range の中のセルを、画面が描く形にする。
/// 戻りは {"cells": [[行, 列, 表示の文字, 塗り, 文字の色, flags], ...], "borders": [border_json, ...]}。cells は行、列の順。
/// - 塗りと文字の色は #RRGGBB か null（null は塗り無し、文字は既定の色）
/// - flags は FLAG_BOLD、FLAG_ITALIC、揃え（FLAG_ALIGN_SHIFT から 2 ビット）、FLAG_NUMBER、FLAG_WRAP、FLAG_NOTE の和
/// - 罫線のあるセルだけ、7 つ目に borders の位置を足す。borders は塊の中の罫線を、書式の表の番号ごとに、初めて出た順に 1 回ずつ持つ
///   WHY 罫線をセルごとに書かない: 実際のブックで、塊の JSON の 6 割がセルごとに同じ罫線を繰り返した形だった
///   （左上の塊で 164KB のうち 101KB、異なる罫線は 15 個。2026-12-06）
/// - cf を渡すと、条件付き書式が当てる塗り、太字、斜体、文字の色を、セルの書式より優先して重ねる
/// 文字も塗りも罫線も無いセルは入れない。
pub fn grid_chunk(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  range : @core.Range,
  colors : @core.ColorContext,
  cf : (@core.CfPlan, @core.CfEvaluator)?,
) -> Json {
  let st = wb.styles
  let cells : Array[Json] = []
  // 塊で送る罫線の表と、書式の表の罫線の番号（border_id）から表の位置
  let borders : Array[Json] = []
  let border_pos : Map[Int32, Int32] = Map([])
  for row in range.start.row..<=range.end.row {
    for col in range.start.col..<=range.end.col {
      let at : @core.CellRef = { row, col, }
      let cell = sheet.get(at)
      let diff = match cf {
        Some((plan, ev)) =>
          if plan.rules_at(at).is_empty() {
            None
          } else {
            Some(plan.evaluate(sheet, st.dxfs, at, ev).format)
          }
        None => None
      }
      if cell is None && diff is None {
        continue
      }
      let style = match cell {
        Some(c) => c.style
        None => 0
      }
      let (base_fill, font, horizontal, wrap, border) = match
        st.cell_formats.get(style) {
        Some(xf) =>
          (
            match st.fills.get(xf.fill_id) {
              Some(Solid(c)) => c.to_hex(colors)
              _ => None
            },
            st.fonts.get(xf.font_id).unwrap_or(@core.Font::default()),
            xf.horizontal,
            xf.wrap,
            st.borders.get(xf.border_id).unwrap_or(@core.Border::none()),
          )
        None =>
          (
            None,
            @core.Font::default(),
            @core.HAlign::General,
            false,
            @core.Border::none(),
          )
      }
      let mut fill = base_fill
      let mut bold = font.bold
      let mut italic = font.italic
      let mut color = match font.color {
        Some(c) => c.to_hex(colors)
        None => None
      }
      match diff {
        Some(d) => {
          match d.fill {
            Some(Solid(c)) => fill = c.to_hex(colors)
            Some(NoFill) => fill = None
            _ => ()
          }
          if d.bold is Some(b) {
            bold = b
          }
          if d.italic is Some(i) {
            italic = i
          }
          match d.font_color {
            Some(c) => color = c.to_hex(colors)
            None => ()
          }
        }
        None => ()
      }
      let value = match cell {
        Some(c) => c.value
        None => Empty
      }
      let text = match cell_view(wb, sheet, at) {
        Some(v) => v.text
        None => ""
      }
      let has_border = border != @core.Border::none()
      let has_note = cell is Some({ note: Some(_), .. })
      if text == "" && fill is None && !has_border && !has_note {
        continue
      }
      let align = match cell_align(horizontal, value) {
        Left => 0
        Right => 1
        Center => 2
      }
      let flags = (if bold { FLAG_BOLD } else { 0 }) |
        (if italic { FLAG_ITALIC } else { 0 }) |
        (align << FLAG_ALIGN_SHIFT) |
        (if value is Number(_) { FLAG_NUMBER } else { 0 }) |
        (if wrap { FLAG_WRAP } else { 0 }) |
        (if has_note { FLAG_NOTE } else { 0 })
      let opt = fn(s : String?) -> Json {
        match s {
          Some(s) => Json::string(s)
          None => Json::null()
        }
      }
      let item = [
        Json::number(row.to_double()),
        Json::number(col.to_double()),
        Json::string(text),
        opt(fill),
        opt(color),
        Json::number(flags.to_double()),
      ]
      // 罫線の無いセルは 6 つで終える（塊の大きさを増やさない）
      if has_border {
        // 罫線があるのは、書式の表にある xf の border_id を引けたときだけ
        let id = st.cell_formats[style].border_id
        let i = match border_pos.get(id) {
          Some(i) => i
          None => {
            borders.push(border_json(border, colors))
            border_pos.set(id, borders.length() - 1)
            borders.length() - 1
          }
        }
        item.push(Json::number(i.to_double()))
      }
      cells.push(Json::array(item))
    }
  }
  { "cells": Json::array(cells), "borders": Json::array(borders) }
}

///|
/// 罫線を画面に送る形。[上, 右, 下, 左] の辺ごとに、線が無ければ null、あれば [太さ, 線の種類, 色]。
/// 太さは画面のピクセル（1〜3）。線の種類は 0 実線、1 点線、2 破線、3 一点鎖線、4 二点鎖線、5 二重線。
/// 色は #RRGGBB で、自動の色と読めない色は黒。
pub fn border_json(b : @core.Border, colors : @core.ColorContext) -> Json {
  let side = fn(s : @core.BorderSide?) -> Json {
    guard s is Some(s) else { return Json::null() }
    let (weight, dash) = line_look(s.style)
    let color = match s.color {
      Some(c) => c.to_hex(colors).unwrap_or("#000000")
      None => "#000000"
    }
    [
      Json::number(weight.to_double()),
      Json::number(dash.to_double()),
      Json::string(color),
    ]
  }
  [side(b.top), side(b.right), side(b.bottom), side(b.left)]
}

///|
/// 線の種類を、画面で描く（太さ, 線の種類）にする。斜めの一点鎖線は一点鎖線で描く。
fn line_look(style : @core.LineStyle) -> (Int32, Int32) {
  match style {
    Thin => (1, 0)
    Medium => (2, 0)
    Thick => (3, 0)
    Hair | Dotted => (1, 1)
    Dashed => (1, 2)
    DashDot => (1, 3)
    DashDotDot => (1, 4)
    Double => (3, 5)
    MediumDashed => (2, 2)
    MediumDashDot | SlantDashDot => (2, 3)
    MediumDashDotDot => (2, 4)
  }
}
