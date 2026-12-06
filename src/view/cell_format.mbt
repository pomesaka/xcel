///|
/// セルの書式（xf）で決めた太字、塗り、横の揃え。画面の書式の帯が、打つ先のセルの今の書式として出す（GET /api/cell の format）。
/// 塊（grid_chunk）は描く色と揃え（条件付き書式を重ね、標準の揃えを値の型で決めた後）を持つので、帯はそれを読まない。
/// 塊の色を読むと、条件付き書式の塗りを「塗りなし」で外せない色として出し、値の無いセル（塊に入らない）の太字を出せない。
#derive(Eq, Debug)
pub(all) struct CellFormatView {
  bold : Bool
  /// 単色の塗りの `#RRGGBB`。塗りが無いか、単色でなければ None
  fill : String?
  horizontal : @core.HAlign
  /// 表示の形式の文字（`0.00`。組み込みの番号は対応する文字）。番号がどこにも無ければ None
  num_fmt : String?
}

///|
/// cell の書式。セルが無ければ書式 0。
pub fn cell_format(
  wb : @core.Workbook,
  cell : @core.Cell?,
  colors : @core.ColorContext,
) -> CellFormatView {
  let st = wb.styles
  let style = match cell {
    Some(c) => c.style
    None => 0
  }
  match st.cell_formats.get(style) {
    Some(xf) =>
      {
        bold: st.fonts.get(xf.font_id).unwrap_or(@core.Font::default()).bold,
        fill: match st.fills.get(xf.fill_id) {
          Some(Solid(c)) => c.to_hex(colors)
          _ => None
        },
        horizontal: xf.horizontal,
        num_fmt: st.num_fmt_code(xf.num_fmt_id),
      }
    None =>
      {
        bold: false,
        fill: None,
        horizontal: General,
        num_fmt: Some("General"),
      }
  }
}

///|
/// `{"bold", "fill": "#RRGGBB" | null, "align"}`。align は parse_align の綴りで、帯のボタンに無い揃え（繰り返し、両端など）は null。
pub fn CellFormatView::to_json(self : CellFormatView) -> Json {
  {
    "bold": Json::boolean(self.bold),
    "fill": match self.fill {
      Some(h) => Json::string(h)
      None => Json::null()
    },
    "align": match self.horizontal {
      General => Json::string("general")
      Left => Json::string("left")
      Center => Json::string("center")
      Right => Json::string("right")
      _ => Json::null()
    },
    "num_fmt": match self.num_fmt {
      Some(code) => Json::string(code)
      None => Json::null()
    },
  }
}
