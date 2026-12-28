///|
/// 書式の番号の見た目。画面の格子（grid.mbt）、打つ先のセルの書式（cell_format.mbt）、xcel check の規則が、同じ引き方で
/// 読む。表に無い番号（壊れたブックの s 属性）は既定の見た目にする。
#derive(Eq)
priv struct Look {
  font : @core.Font
  fill : @core.Fill
  border : @core.Border
  horizontal : @core.HAlign
  vertical : @core.VAlign
  wrap : Bool
  num_fmt_id : Int32
}

///|
fn look_of(st : @core.StyleTable, style : Int32) -> Look {
  match st.cell_formats.get(style) {
    Some(xf) =>
      {
        font: st.fonts.get(xf.font_id).unwrap_or(@core.Font::default()),
        fill: st.fills.get(xf.fill_id).unwrap_or(NoFill),
        border: st.borders.get(xf.border_id).unwrap_or(@core.Border::none()),
        horizontal: xf.horizontal,
        vertical: xf.vertical,
        wrap: xf.wrap,
        num_fmt_id: xf.num_fmt_id,
      }
    None =>
      {
        font: @core.Font::default(),
        fill: NoFill,
        border: @core.Border::none(),
        horizontal: General,
        vertical: Bottom,
        wrap: false,
        num_fmt_id: 0,
      }
  }
}

///|
/// 塗りの色（`#RRGGBB`）。塗りの無いセル、模様の塗り、解けない色は None。
fn Look::fill_hex(self : Look, colors : @core.ColorContext) -> String? {
  match self.fill {
    Solid(c) => c.to_hex(colors)
    _ => None
  }
}
