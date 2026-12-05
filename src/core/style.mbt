///|
/// 文字の書式のうち、表示に使うもの。xlsx の `<font>`。
#derive(Eq, Debug)
pub(all) struct Font {
  bold : Bool
  italic : Bool
  color : Color?
}

///|
pub fn Font::default() -> Font {
  { bold: false, italic: false, color: None, }
}

///|
/// 塗り。xlsx の `<fill>`。
#derive(Eq, Debug)
pub(all) enum Fill {
  /// `patternType="none"`。
  NoFill
  /// `patternType="solid"` の `fgColor`。
  Solid(Color)
  /// solid 以外の模様（gray125 など）とグラデーション。表示はまだ再現せず、種類の名前だけ持つ。
  Other(String)
}

///|
/// セルの書式（xlsx の cellXfs の `<xf>`）。番号は StyleTable の中の位置。
#derive(Eq, Debug)
pub(all) struct CellFormat {
  /// 0〜49 は組み込み、それ以外は StyleTable::num_fmts の番号。
  num_fmt_id : Int32
  font_id : Int32
  fill_id : Int32
}

///|
/// 条件付き書式が当てる差分の書式（xlsx の dxfs の `<dxf>`）。書かれた項目だけ持つ。
#derive(Eq, Debug)
pub(all) struct DiffFormat {
  num_fmt : String?
  bold : Bool?
  italic : Bool?
  font_color : Color?
  fill : Fill?
}

///|
/// ブックの書式の表。セルは cell_formats の番号を持つ。
/// fonts などの配列は、読み込む側が StyleTable::new() の後に push して埋める。
pub struct StyleTable {
  /// 組み込みでない表示の形式。番号から書式の文字列へ。読んだ写しと食い違わないよう、set_num_fmt で書く。
  priv num_fmts : Map[Int32, String]
  fonts : Array[Font]
  fills : Array[Fill]
  cell_formats : Array[CellFormat]
  dxfs : Array[DiffFormat]
  /// num_fmt_id ごとに読んだ NumFmt。セルごとに読み直さないための写し。
  priv parsed : Map[Int32, Result[NumFmt, NumFmtError]]
}

///|
/// 書式が 1 つも無いブック。xlsx は少なくとも 1 つの font、2 つの fill、1 つの xf を持つので、それに合わせる。
pub fn StyleTable::new() -> StyleTable {
  {
    num_fmts: {},
    fonts: [Font::default()],
    fills: [NoFill, Other("gray125")],
    cell_formats: [{ num_fmt_id: 0, font_id: 0, fill_id: 0, }],
    dxfs: [],
    parsed: {},
  }
}

///|
/// 表示の形式の番号を書式の文字列にする。組み込みでも num_fmts にも無い番号は None。
/// ブックに書かれた番号が組み込みの番号と重なるときは、ブックの書式を使う。
pub fn StyleTable::num_fmt_code(
  self : StyleTable,
  id : Int32,
  locale~ : Locale = Locale::en_us(),
) -> String? {
  match self.num_fmts.get(id) {
    Some(code) => Some(code)
    None => builtin_numfmt(id, locale~)
  }
}

///|
/// セルの書式の番号から、読んだ表示の形式を引く。番号が範囲の外か、表示の形式の番号が
/// どこにも無ければ Err(Invalid)。
pub fn StyleTable::num_fmt_of(
  self : StyleTable,
  style : Int32,
) -> Result[NumFmt, NumFmtError] {
  guard style >= 0 && style < self.cell_formats.length() else {
    return Err(Invalid("書式の番号 \{style} が cellXfs に無い"))
  }
  let id = self.cell_formats[style].num_fmt_id
  match self.parsed.get(id) {
    Some(r) => r
    None => {
      let r = match self.num_fmt_code(id) {
        Some(code) => NumFmt::parse(code)
        None =>
          Err(Invalid("表示の形式の番号 \{id} が numFmts に無い"))
      }
      self.parsed.set(id, r)
      r
    }
  }
}

///|
/// 組み込みでない表示の形式を足すか書き換える。
pub fn StyleTable::set_num_fmt(
  self : StyleTable,
  id : Int32,
  code : String,
) -> Unit {
  self.num_fmts.set(id, code)
  self.parsed.remove(id)
}

///|
/// 組み込みでない表示の形式を、番号の順に返す。
pub fn StyleTable::custom_num_fmts(self : StyleTable) -> Array[(Int32, String)] {
  let out = self.num_fmts.iter().collect()
  out.sort_by_key(fn(p) { p.0 })
  out
}
