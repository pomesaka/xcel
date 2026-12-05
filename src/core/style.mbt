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
  /// StyleTable::borders の番号。
  border_id : Int32
  /// 横の揃え（`<alignment horizontal>`）。書かれていなければ General。
  horizontal : HAlign
}

///|
/// 書かなかった項目を既定（組み込みの番号 0、既定の文字と塗り、標準の揃え）にした書式。
pub fn CellFormat::new(
  num_fmt_id~ : Int32 = 0,
  font_id~ : Int32 = 0,
  fill_id~ : Int32 = 0,
  border_id~ : Int32 = 0,
  horizontal~ : HAlign = General,
) -> CellFormat {
  { num_fmt_id, font_id, fill_id, border_id, horizontal, }
}

///|
/// 罫線（xlsx の `<border>`）。辺ごとに、線が無ければ None。斜めの線は持たない。
#derive(Eq, Debug)
pub(all) struct Border {
  left : BorderSide?
  right : BorderSide?
  top : BorderSide?
  bottom : BorderSide?
}

///|
/// 線の無い罫線。
pub fn Border::none() -> Border {
  { left: None, right: None, top: None, bottom: None, }
}

///|
/// 罫線の 1 つの辺。color が None なら自動の色（黒）。
#derive(Eq, Debug)
pub(all) struct BorderSide {
  style : LineStyle
  color : Color?
}

///|
/// 罫線の線の種類。xlsx の ST_BorderStyle から none を除いたもの。
#derive(Eq, Debug)
pub(all) enum LineStyle {
  Thin
  Medium
  Thick
  Hair
  Dotted
  Dashed
  DashDot
  DashDotDot
  Double
  MediumDashed
  MediumDashDot
  MediumDashDotDot
  SlantDashDot
}

///|
/// `style` の属性の値から。none と知らない綴りは None（線を引かない）。
pub fn LineStyle::parse(s : StringView) -> LineStyle? {
  match s {
    "thin" => Some(Thin)
    "medium" => Some(Medium)
    "thick" => Some(Thick)
    "hair" => Some(Hair)
    "dotted" => Some(Dotted)
    "dashed" => Some(Dashed)
    "dashDot" => Some(DashDot)
    "dashDotDot" => Some(DashDotDot)
    "double" => Some(Double)
    "mediumDashed" => Some(MediumDashed)
    "mediumDashDot" => Some(MediumDashDot)
    "mediumDashDotDot" => Some(MediumDashDotDot)
    "slantDashDot" => Some(SlantDashDot)
    _ => None
  }
}

///|
/// 横の揃え。xlsx の ST_HorizontalAlignment。
#derive(Eq, Debug)
pub(all) enum HAlign {
  /// 値の型で決める（数は右、文字は左、真偽値とエラー値は中央）
  General
  Left
  Center
  Right
  /// 幅いっぱいまで文字を繰り返す
  Fill
  Justify
  /// 選択範囲内で中央
  CenterContinuous
  Distributed
}

///|
/// `horizontal` の属性の値から。知らない綴りは None。
pub fn HAlign::parse(s : StringView) -> HAlign? {
  match s {
    "general" => Some(General)
    "left" => Some(Left)
    "center" => Some(Center)
    "right" => Some(Right)
    "fill" => Some(Fill)
    "justify" => Some(Justify)
    "centerContinuous" => Some(CenterContinuous)
    "distributed" => Some(Distributed)
    _ => None
  }
}

///|
/// 条件付き書式が当てる差分の書式（xlsx の dxfs の `<dxf>`）。書かれた項目だけ持つ。
///
/// fill の色の読み方がセルの書式と違う。dxf の塗りは、patternType を省いて solid とし、
/// 色を fgColor でなく bgColor に書くことが多い（ECMA-376 の patternFill の記述と openpyxl の文書による。
/// このリポジトリの実物では未検証）。読む側は、dxf では bgColor を Solid の色にする。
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
  borders : Array[Border]
  cell_formats : Array[CellFormat]
  dxfs : Array[DiffFormat]
  /// 番号 14 と 22 の書式と、月と曜日の名前を決めるロケール。読んだ写しと食い違わないよう、
  /// ロケールはここだけに持ち、set_locale で変える。
  priv mut locale : Locale
  /// num_fmt_id ごとに読んだ NumFmt。セルごとに読み直さないための写し。
  priv parsed : Map[Int32, Result[NumFmt, NumFmtError]]
  /// with_num_fmt で足した書式の番号から、元にした書式の番号へ。保存は元の xf を写して表示の形式だけを替える
  priv derived : Map[Int32, Int32]
  /// 色を #RRGGBB に直す表。theme1.xml の clrScheme と styles.xml の indexedColors の写し。
  priv mut colors : ColorContext
}

///|
/// 書式が 1 つも無いブック。Excel が新しいブックに書く styles.xml（font 1 つ、fill 2 つ、xf 1 つ）に合わせる（未検証）。
pub fn StyleTable::new() -> StyleTable {
  {
    num_fmts: Map([]),
    fonts: [Font::default()],
    fills: [NoFill, Other("gray125")],
    borders: [Border::none()],
    cell_formats: [CellFormat::new()],
    dxfs: [],
    locale: Locale::en_us(),
    parsed: Map([]),
    derived: Map([]),
    colors: { theme: [], indexed: None, },
  }
}

///|
/// 表示の形式の番号を書式の文字列にする。組み込みでも num_fmts にも無い番号は None。
/// ブックに書かれた番号が組み込みの番号と重なるときは、ブックの書式を使う。
pub fn StyleTable::num_fmt_code(self : StyleTable, id : Int32) -> String? {
  match self.num_fmts.get(id) {
    Some(code) => Some(code)
    None => builtin_numfmt(id, locale=self.locale)
  }
}

///|
/// セルの書式の番号から、読んだ表示の形式を引く。
/// - 番号が cellXfs の範囲の外か、表示の形式の番号がどこにも無ければ Err(Invalid)
/// - 東アジアの組み込みの番号（27〜36、50〜81）は、styles.xml に書かれずに使われることがあり、
///   まだ持っていないので Err(Unsupported)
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
          if (id >= 27 && id <= 36) || (id >= 50 && id <= 81) {
            Err(
              Unsupported("東アジアの組み込みの表示の形式 \{id}"),
            )
          } else {
            Err(Invalid("表示の形式の番号 \{id} が numFmts に無い"))
          }
      }
      self.parsed.set(id, r)
      r
    }
  }
}

///|
/// 色を #RRGGBB に直す表。テーマの無いブックは theme が空で、テーマの色は None になる。
pub fn StyleTable::colors(self : StyleTable) -> ColorContext {
  self.colors
}

///|
pub fn StyleTable::set_colors(self : StyleTable, colors : ColorContext) -> Unit {
  self.colors = colors
}

///|
pub fn StyleTable::locale(self : StyleTable) -> Locale {
  self.locale
}

///|
/// ロケールを変える。番号 14 と 22 の書式が変わるので、読んだ写しを捨てる。
pub fn StyleTable::set_locale(self : StyleTable, locale : Locale) -> Unit {
  self.locale = locale
  self.parsed.clear()
}

///|
/// 書式 style の表示の形式だけを num_fmt_id に替えた書式の番号。同じ元と形式で前に足した書式があればそれを返し、
/// 無ければ cell_formats の後ろに足す。cell_formats に無い style は 0 番を元にする。
/// 罫線や配置のうちモデルが持たない項目（縦の揃え、折り返し、保護）も元と同じにするため、
/// 読んだ表の中の同じ見た目の書式は探さず、元を derived_from に覚える。
pub fn StyleTable::with_num_fmt(
  self : StyleTable,
  style : Int32,
  num_fmt_id : Int32,
) -> Int32 {
  let base = if style >= 0 && style < self.cell_formats.length() {
    style
  } else {
    0
  }
  for i, b in self.derived {
    if b == base && self.cell_formats[i].num_fmt_id == num_fmt_id {
      return i
    }
  }
  let i = self.cell_formats.length()
  self.cell_formats.push({ ..self.cell_formats[base], num_fmt_id, })
  self.derived.set(i, base)
  i
}

///|
/// with_num_fmt で足した書式なら、元にした書式の番号。
pub fn StyleTable::derived_from(self : StyleTable, style : Int32) -> Int32? {
  self.derived.get(style)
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
