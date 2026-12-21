///|
/// 画面が一度に取りにいくセルの塊の大きさ（行、列）。画面はこの値を SheetShape の chunk から読む。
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
/// GET /api/sheet の返事。画面に送るシートの形で、セルの中身は含めず、grid_chunk で塊ごとに取る。サーバーは of_sheet で組んで
/// to_json で書き、画面は of_json で読む。
/// `{"name", "rows", "cols", "default_row_height", "default_col_width", "col_widths", "row_heights", "hidden_rows",
/// "hidden_cols", "freeze", "merges", "filter", "chunk"}`。
#derive(Eq, Debug)
pub(all) struct SheetShape {
  name : String
  /// 描く範囲の行と列の数（値か書式を持つセルと結合の最後まで。少なくとも固定した行と列まで）
  rows : Int32
  cols : Int32
  /// ポイント
  default_row_height : Double
  /// 文字の幅を単位にした幅。無ければ None（JSON は null）
  default_col_width : Double?
  /// (min, max, 幅)。列の番号は 0 から、両端を含む。幅の無い列は入れない。JSON は [min, max, 幅]
  col_widths : Array[(Int32, Int32, Double)]
  /// (行, 高さ（ポイント）)。JSON は [行, 高さ]
  row_heights : Array[(Int32, Double)]
  hidden_rows : Array[Int32]
  /// (min, max)。JSON は [min, max]
  hidden_cols : Array[(Int32, Int32)]
  /// 固定。JSON は [行の数, 列の数] で、固定が無ければ [0, 0]
  freeze : @core.Freeze?
  /// JSON は [r0, c0, r1, c1]（両端を含む）
  merges : Array[@core.Range]
  /// オートフィルター（filter_to_json の形。kept の列の xml は入れない）か null。画面が見出しの ▼ と条件を出す。
  /// JSON のまま持つのは、画面が解釈しない条件の列（kept）を持つフィルターを、直せないフィルターとして読み分けるため
  /// （web の sheet_filter_of_json）
  filter : Json
  /// (CHUNK_ROWS, CHUNK_COLS)
  chunk : (Int32, Int32)
}

///|
/// 行 0 から n 行の高さ（CSS ピクセル）。隠した行は 0。画面の格子と撮影の大きさが、ともにこれで決まる。
pub fn SheetShape::row_px_list(self : SheetShape, n : Int32) -> Array[Double] {
  let heights = Array::make(n, row_px(self.default_row_height))
  for p in self.row_heights {
    if p.0 >= 0 && p.0 < n {
      heights[p.0] = row_px(p.1)
    }
  }
  for r in self.hidden_rows {
    if r >= 0 && r < n {
      heights[r] = 0.0
    }
  }
  heights
}

///|
/// 列 0 から n 列の幅（CSS ピクセル）。隠した列は 0。
pub fn SheetShape::col_px_list(self : SheetShape, n : Int32) -> Array[Double] {
  let widths = Array::make(
    n,
    col_px(self.default_col_width.unwrap_or(default_col_width)),
  )
  for p in self.col_widths {
    let w = col_px(p.2)
    for c in @cmp.maximum(p.0, 0)..<=@cmp.minimum(p.1, n - 1) {
      widths[c] = w
    }
  }
  for p in self.hidden_cols {
    for c in @cmp.maximum(p.0, 0)..<=@cmp.minimum(p.1, n - 1) {
      widths[c] = 0.0
    }
  }
  widths
}

///|
/// シート sheet の形。
pub fn SheetShape::of_sheet(sheet : @core.Sheet) -> SheetShape {
  let mut last_row = -1
  let mut last_col = -1
  match sheet.used_range() {
    Some(r) => {
      last_row = r.end.row
      last_col = r.end.col
    }
    None => ()
  }
  let merges = sheet.merges()
  for m in merges {
    last_row = @cmp.maximum(last_row, m.end.row)
    last_col = @cmp.maximum(last_col, m.end.col)
  }
  let (frozen_rows, frozen_cols) = match sheet.freeze() {
    Some(f) => (f.rows, f.cols)
    None => (0, 0)
  }
  let col_widths = []
  let hidden_cols = []
  for c in sheet.columns() {
    if c.width is Some(w) {
      col_widths.push((c.min, c.max, w))
    }
    if c.hidden {
      hidden_cols.push((c.min, c.max))
    }
  }
  let row_heights = []
  let hidden_rows = []
  for p in sheet.rows_with_info() {
    if p.1.height is Some(h) {
      row_heights.push((p.0, h.points()))
    }
    if p.1.hidden {
      hidden_rows.push(p.0)
    }
  }
  {
    name: sheet.name(),
    rows: @cmp.maximum(last_row + 1, frozen_rows),
    cols: @cmp.maximum(last_col + 1, frozen_cols),
    default_row_height: sheet.default_row_height(),
    default_col_width: sheet.default_col_width(),
    col_widths,
    row_heights,
    hidden_rows,
    hidden_cols,
    freeze: sheet.freeze(),
    merges: merges.copy(),
    filter: match sheet.auto_filter() {
      Some(f) => filter_to_json(f)
      None => Json::null()
    },
    chunk: (CHUNK_ROWS, CHUNK_COLS),
  }
}

///|
pub fn SheetShape::to_json(self : SheetShape) -> Json {
  let n = (i : Int32) => Json::number(i.to_double())
  {
    "name": Json::string(self.name),
    "rows": n(self.rows),
    "cols": n(self.cols),
    "default_row_height": Json::number(self.default_row_height),
    "default_col_width": match self.default_col_width {
      Some(w) => Json::number(w)
      None => Json::null()
    },
    "col_widths": Json::array(
      self.col_widths.map(c => [n(c.0), n(c.1), Json::number(c.2)]),
    ),
    "row_heights": Json::array(
      self.row_heights.map(r => [n(r.0), Json::number(r.1)]),
    ),
    "hidden_rows": Json::array(self.hidden_rows.map(n)),
    "hidden_cols": Json::array(self.hidden_cols.map(c => [n(c.0), n(c.1)])),
    "freeze": match self.freeze {
      Some(f) => [n(f.rows), n(f.cols)]
      None => [n(0), n(0)]
    },
    "merges": Json::array(
      self.merges.map(m => {
        [n(m.start.row), n(m.start.col), n(m.end.row), n(m.end.col)]
      }),
    ),
    "filter": self.filter,
    "chunk": [n(self.chunk.0), n(self.chunk.1)],
  }
}

///|
pub fn SheetShape::of_json(j : Json) -> Result[SheetShape, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let int = (key : String) => reply_int(o, key)
  let num = (x : Json) => {
    match x {
      Number(d, ..) => Some(d)
      _ => None
    }
  }
  let ints = (x : Json, len : Int32) => {
    match x {
      Array(list) if list.length() == len => {
        let out = []
        for v in list {
          match v {
            Number(d, ..) => out.push(d.to_int())
            _ => return None
          }
        }
        Some(out)
      }
      _ => None
    }
  }
  let name = match reply_text(o, "name") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let rows = match int("rows") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let cols = match int("cols") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  guard o.get("default_row_height").bind(num) is Some(default_row_height) else {
    return Err("default_row_height が数でない")
  }
  let default_col_width = match o.get("default_col_width") {
    Some(Null) => None
    Some(Number(w, ..)) => Some(w)
    _ => return Err("default_col_width が数でも null でもない")
  }
  let col_widths = match
    required_list(o, "col_widths", c => {
      match c {
        Array([Number(a, ..), Number(b, ..), Number(w, ..)]) =>
          Ok((a.to_int(), b.to_int(), w))
        _ => Err("col_widths の項目を読めない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let row_heights = match
    required_list(o, "row_heights", r => {
      match r {
        Array([Number(a, ..), Number(h, ..)]) => Ok((a.to_int(), h))
        _ => Err("row_heights の項目を読めない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let hidden_rows = match
    required_list(o, "hidden_rows", r => {
      match r {
        Number(a, ..) => Ok(a.to_int())
        _ => Err("hidden_rows の項目を読めない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let hidden_cols = match
    required_list(o, "hidden_cols", c => {
      match ints(c, 2) {
        Some(p) => Ok((p[0], p[1]))
        None => Err("hidden_cols の項目を読めない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  // 固定の数は 0 以上（@core.Sheet::set_freeze と同じ決まり）。[0, 0] は固定が無い
  guard o.get("freeze").bind(f => ints(f, 2)) is Some(freeze) &&
    freeze[0] >= 0 &&
    freeze[1] >= 0 else {
    return Err("freeze を読めない")
  }
  let merges = match
    required_list(o, "merges", m => {
      match ints(m, 4) {
        Some(p) =>
          Ok(@core.Range::{
            start: { row: p[0], col: p[1], },
            end: { row: p[2], col: p[3], },
          })
        None => Err("merges の項目を読めない")
      }
    }) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  guard o.get("filter") is Some(filter) else { return Err("filter が無い") }
  guard o.get("chunk").bind(c => ints(c, 2)) is Some(chunk) else {
    return Err("chunk を読めない")
  }
  Ok({
    name,
    rows,
    cols,
    default_row_height,
    default_col_width,
    col_widths,
    row_heights,
    hidden_rows,
    hidden_cols,
    freeze: if freeze[0] == 0 && freeze[1] == 0 {
      None
    } else {
      Some({ rows: freeze[0], cols: freeze[1], })
    },
    merges,
    filter,
    chunk: (chunk[0], chunk[1]),
  })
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
/// 下線（フォントの `<u>`。種類は問わず、画面は一本線で描く）。xf だけで決まるので、塊の xfs の見た目の flags に入る。
pub const FLAG_UNDERLINE : Int32 = 512

///|
/// 縦の揃えは 7 ビット目から 2 ビット（0 下、1 中央、2 上）。xf だけで決まるので、塊の xfs の見た目の flags に入る。
/// 読むのは valign_of_flags。
pub const FLAG_VALIGN_SHIFT : Int32 = 7

///|
/// 縦の揃え v を、塊の flags のビットにする。描き分けない揃えは近いものにする。両端揃えは上、均等割り付けは中央。
/// FIXME: Excel は、両端揃えと均等割り付けの折り返した行をセルの高さいっぱいに広げて置く。今は 1 つの塊のまま置く
pub fn valign_flags(v : @core.VAlign) -> Int32 {
  let code = match v {
    Bottom => 0
    Center | Distributed => 1
    Top | Justify => 2
  }
  code << FLAG_VALIGN_SHIFT
}

///|
/// 塊の flags から、描く縦の揃え（Top、Center、Bottom のどれか）。valign_flags の逆。
pub fn valign_of_flags(flags : Int32) -> @core.VAlign {
  match (flags >> FLAG_VALIGN_SHIFT) & 3 {
    1 => Center
    2 => Top
    _ => Bottom
  }
}

///|
/// range の中のセルを、画面が描く形にする。読むのは each_chunk_cell（画面とテストはこれを通す）。
/// 戻りは {"xfs": {xf: [塗り, 文字の色, 見た目の flags, 罫線の位置]}, "borders": [border_json, ...],
///   "cells": [[行, 列, 表示の文字, xf, flags, 上書き?], ...], "runs": [[行, 始めの列, 終わりの列, xf], ...]}。
/// - xfs は、塊に出たセルの書式（styles.xml の cellXfs の番号）だけを、色を解いて持つ。鍵は番号の文字
///   - 塗りと文字の色は #RRGGBB か null（null は塗り無し、文字は既定の色）
///   - 見た目の flags は FLAG_BOLD、FLAG_ITALIC、FLAG_UNDERLINE、FLAG_WRAP、縦の揃え（valign_flags）の和。罫線の位置は borders の位置か null
/// - cells の flags は、揃え（FLAG_ALIGN_SHIFT から 2 ビット）、FLAG_NUMBER、FLAG_NOTE の和（値とセルで決まる分）
/// - 上書きは、条件付き書式で見た目が xf と変わったセルだけに付く [塗り, 文字の色, FLAG_BOLD と FLAG_ITALIC の和]
/// - runs は、文字もメモも上書きも無いセルのうち、同じ行で続く同じ xf のものを 1 件にまとめる（両端を含む）
///   WHY まとめる: 実際のブックの塊は、64 × 32 の全部が文字の無い罫線だけのセルで、1 件ずつ送ると 1 塊 66KB だった
///   （2026-12-06）。xf ごとに見た目を 1 回だけ送るのも同じ理由
/// - borders は塊の中の罫線を、書式の表の番号ごとに、初めて出た順に 1 回ずつ持つ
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
  let runs : Array[Json] = []
  let xfs : Map[Int32, Json] = Map([])
  // 塊で送る罫線の表と、書式の表の罫線の番号（border_id）から表の位置
  let borders : Array[Json] = []
  let border_pos : Map[Int32, Int32] = Map([])
  // まとめている途中の runs の 1 件（行, 始めの列, 終わりの列, xf）
  let mut run : (Int32, Int32, Int32, Int32)? = None
  let flush = fn(r : (Int32, Int32, Int32, Int32)?) {
    if r is Some((row, c0, c1, xf)) {
      runs.push([
        Json::number(row.to_double()),
        Json::number(c0.to_double()),
        Json::number(c1.to_double()),
        Json::number(xf.to_double()),
      ])
    }
  }
  let font_flags = fn(b : Bool, i : Bool) {
    (if b { FLAG_BOLD } else { 0 }) | (if i { FLAG_ITALIC } else { 0 })
  }
  let opt = fn(s : String?) -> Json {
    match s {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  // 書式の番号から（塗り, 文字, 横の揃え, 縦の揃えと折り返しの flags, 罫線）
  let look = fn(style : Int32) {
    let l = look_of(st, style)
    (
      l.fill_hex(colors),
      l.font,
      l.horizontal,
      valign_flags(l.vertical) | (if l.wrap { FLAG_WRAP } else { 0 }),
      l.border,
    )
  }
  // 塊に出た xf の見た目を、初めて出たときに 1 回だけ xfs に入れる
  let add_xf = fn(
    style : Int32,
    base_fill : String?,
    font : @core.Font,
    layout : Int32,
    border : @core.Border,
  ) {
    if !xfs.contains(style) {
      // 罫線があるのは、書式の表にある xf の border_id を引けたときだけ
      let pos = if border != @core.Border::none() {
        let id = st.cell_formats[style].border_id
        match border_pos.get(id) {
          Some(i) => Json::number(i.to_double())
          None => {
            borders.push(border_json(border, colors))
            border_pos.set(id, borders.length() - 1)
            Json::number((borders.length() - 1).to_double())
          }
        }
      } else {
        Json::null()
      }
      let flags = font_flags(font.bold, font.italic) |
        (if font.underline is Some(_) { FLAG_UNDERLINE } else { 0 }) |
        layout
      xfs[style] = [
        opt(base_fill),
        opt(
          match font.color {
            Some(c) => c.to_hex(colors)
            None => None
          },
        ),
        Json::number(flags.to_double()),
        pos,
      ]
    }
  }
  // 1 つのセルを cells か runs に入れる。帯のセルも、条件付き書式の規則がかかればここを通る
  let visit = fn(row : Int32, col : Int32) -> Unit {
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
      return
    }
    let style = match cell {
      Some(c) => c.style
      None => 0
    }
    let (base_fill, font, horizontal, layout, border) = look(style)
    let base_color = match font.color {
      Some(c) => c.to_hex(colors)
      None => None
    }
    let mut fill = base_fill
    let mut bold = font.bold
    let mut italic = font.italic
    let mut color = base_color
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
      return
    }
    add_xf(style, base_fill, font, layout, border)
    let changed = fill != base_fill ||
      color != base_color ||
      bold != font.bold ||
      italic != font.italic
    if text == "" && !has_note && !changed {
      run = match run {
        Some((r, c0, c1, x)) if r == row && c1 + 1 == col && x == style =>
          Some((r, c0, col, x))
        prev => {
          flush(prev)
          Some((row, col, col, style))
        }
      }
      return
    }
    let align = match cell_align(horizontal, value) {
      Left => 0
      Right => 1
      Center => 2
    }
    let flags = (align << FLAG_ALIGN_SHIFT) |
      (if value is Number(_) { FLAG_NUMBER } else { 0 }) |
      (if has_note { FLAG_NOTE } else { 0 })
    let item = [
      Json::number(row.to_double()),
      Json::number(col.to_double()),
      Json::string(text),
      Json::number(style.to_double()),
      Json::number(flags.to_double()),
    ]
    if changed {
      item.push([
        opt(fill),
        opt(color),
        Json::number(font_flags(bold, italic).to_double()),
      ])
    }
    cells.push(Json::array(item))
  }
  // 書式の帯は、条件付き書式の規則がかからなければ、セルごとに見ずに帯ごとに runs へ入れる
  // （書式だけのセルは文字もメモも無いので、xf の塗りか罫線があれば runs に入り、無ければ入らない）
  let style_runs = sheet.style_runs(range)
  let mut k = 0
  let no_rules = fn(row : Int32, first : Int32, last : Int32) {
    match cf {
      Some((plan, _)) =>
        first
        .until(last + 1)
        .all(col => plan.rules_at({ row, col, }).is_empty())
      None => true
    }
  }
  for row in range.start.row..<=range.end.row {
    let mut col = range.start.col
    while col <= range.end.col {
      while k < style_runs.length() &&
            (
              style_runs[k].row < row ||
              (style_runs[k].row == row && style_runs[k].last < col)
            ) {
        k = k + 1
      }
      if style_runs.get(k) is Some(seg) &&
        seg.row == row &&
        seg.first == col &&
        no_rules(row, seg.first, seg.last) {
        let (base_fill, font, _, layout, border) = look(seg.style)
        if base_fill is Some(_) || border != @core.Border::none() {
          add_xf(seg.style, base_fill, font, layout, border)
          run = match run {
            Some((r, c0, c1, x)) if r == row &&
              c1 + 1 == seg.first &&
              x == seg.style => Some((r, c0, seg.last, x))
            prev => {
              flush(prev)
              Some((row, seg.first, seg.last, seg.style))
            }
          }
        }
        col = seg.last + 1
        continue
      }
      visit(row, col)
      col = col + 1
    }
  }
  flush(run)
  {
    "xfs": Json::object(
      Map::from_iter(xfs.iter().map(p => (p.0.to_string(), p.1))),
    ),
    "borders": Json::array(borders),
    "cells": Json::array(cells),
    "runs": Json::array(runs),
  }
}

///|
/// 塊（grid_chunk の形）の 1 つのセルの見た目。xf と上書きを解いた後の形。
#derive(Eq, Debug)
pub struct ChunkCell {
  row : Int32
  col : Int32
  text : String
  fill : String?
  color : String?
  /// FLAG_BOLD、FLAG_ITALIC、FLAG_UNDERLINE、横と縦の揃え、FLAG_NUMBER、FLAG_WRAP、FLAG_NOTE の和
  flags : Int32
  /// 塊の borders の位置。罫線が無ければ None
  border : Int32?
}

///|
/// grid_chunk の形の塊を読み、セルごとに f を呼ぶ。runs は 1 セルずつに広げる。順は cells、runs の順で、行と列の順ではない。
/// 読めない件（数でない番地、xfs に無い xf）は飛ばす。
pub fn each_chunk_cell(j : Json, f : (ChunkCell) -> Unit) -> Unit {
  guard j is Object(o) else { return }
  let int = fn(x : Json?) -> Int32? {
    match x {
      Some(Number(n, ..)) => Some(n.to_int())
      _ => None
    }
  }
  let str = fn(x : Json?) -> String? {
    match x {
      Some(String(s)) => Some(s)
      _ => None
    }
  }
  // xf の番号の文字 → (塗り, 文字の色, 見た目の flags, 罫線の位置)
  let xfs : Map[String, (String?, String?, Int32, Int32?)] = Map([])
  if o.get("xfs") is Some(Object(m)) {
    for k, v in m {
      guard v is Array(a) && a.length() >= 4 else { continue }
      xfs[k] = (
        str(a.get(0)),
        str(a.get(1)),
        int(a.get(2)).unwrap_or(0),
        int(a.get(3)),
      )
    }
  }
  let xf_of = fn(x : Json?) {
    match int(x) {
      Some(i) => xfs.get(i.to_string())
      None => None
    }
  }
  if o.get("cells") is Some(Array(list)) {
    for x in list {
      guard x is Array(a) &&
        a.length() >= 5 &&
        int(a.get(0)) is Some(row) &&
        int(a.get(1)) is Some(col) else {
        continue
      }
      // xfs に無い xf は、見た目を既定にして文字だけでも出す（作る側の取りこぼしで文字が消えないように）
      let (fill, color, look, border) = xf_of(a.get(3)).unwrap_or(
        (None, None, 0, None),
      )
      let flags = int(a.get(4)).unwrap_or(0)
      let (fill, color, look) = match a.get(5) {
        Some(Array(u)) =>
          (
            str(u.get(0)),
            str(u.get(1)),
            // 上書きが替えるのは太字と斜体だけ。下線、折り返し、縦の揃えは xf のまま
            // FIXME: 条件付き書式の dxf の下線（<u>）を読まないので、dxf で付ける下線は描かない
            (look & (FLAG_BOLD | FLAG_ITALIC).lnot()) |
            int(u.get(2)).unwrap_or(0),
          )
        _ => (fill, color, look)
      }
      f({
        row,
        col,
        text: str(a.get(2)).unwrap_or(""),
        fill,
        color,
        flags: look | flags,
        border,
      })
    }
  }
  if o.get("runs") is Some(Array(list)) {
    for x in list {
      guard x is Array(a) &&
        int(a.get(0)) is Some(row) &&
        int(a.get(1)) is Some(c0) &&
        int(a.get(2)) is Some(c1) &&
        xf_of(a.get(3)) is Some((fill, color, look, border)) else {
        continue
      }
      for col in c0..<=c1 {
        f({ row, col, text: "", fill, color, flags: look, border, })
      }
    }
  }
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
