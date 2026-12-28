///|
/// 文字の書式のうち、表示に使うもの。xlsx の `<font>`。
#derive(Eq, Debug)
pub(all) struct Font {
  bold : Bool
  italic : Bool
  color : Color?
  /// 下線の種類。None は下線なし（`<u>` が無いか `val="none"`）
  underline : Underline?
}

///|
pub fn Font::default() -> Font {
  { bold: false, italic: false, color: None, underline: None, }
}

///|
/// 下線の種類。xlsx の `<u val>`（ST_UnderlineValues の none 以外）。
#derive(Eq, Debug)
pub(all) enum Underline {
  /// `<u/>`、`val="single"`
  Single
  /// `val="double"`
  Double
  /// `val="singleAccounting"`
  SingleAccounting
  /// `val="doubleAccounting"`
  DoubleAccounting
}

///|
/// 文字の色の替え方。
#derive(Eq, Debug)
pub(all) enum FontColorPatch {
  /// 自動の色に戻す（Font.color を None にし、`<color>` を消す）
  AutoColor
  /// 色を付ける
  SetColor(Color)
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
  /// 縦の揃え（`<alignment vertical>`）。書かれていなければ Bottom（Excel の既定）。
  vertical : VAlign
  /// 折り返す（`<alignment wrapText>`）。書かれていなければ偽。
  wrap : Bool
}

///|
/// 書かなかった項目を既定（組み込みの番号 0、既定の文字と塗り、標準の揃え）にした書式。
pub fn CellFormat::new(
  num_fmt_id~ : Int32 = 0,
  font_id~ : Int32 = 0,
  fill_id~ : Int32 = 0,
  border_id~ : Int32 = 0,
  horizontal~ : HAlign = General,
  vertical~ : VAlign = Bottom,
  wrap~ : Bool = false,
) -> CellFormat {
  { num_fmt_id, font_id, fill_id, border_id, horizontal, vertical, wrap, }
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
/// `style` の属性の値。LineStyle::parse の逆。
pub fn LineStyle::to_attr(self : LineStyle) -> String {
  match self {
    Thin => "thin"
    Medium => "medium"
    Thick => "thick"
    Hair => "hair"
    Dotted => "dotted"
    Dashed => "dashed"
    DashDot => "dashDot"
    DashDotDot => "dashDotDot"
    Double => "double"
    MediumDashed => "mediumDashed"
    MediumDashDot => "mediumDashDot"
    MediumDashDotDot => "mediumDashDotDot"
    SlantDashDot => "slantDashDot"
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
/// `horizontal` の属性の値（HAlign::parse の逆）。
pub fn HAlign::to_attr(self : HAlign) -> String {
  match self {
    General => "general"
    Left => "left"
    Center => "center"
    Right => "right"
    Fill => "fill"
    Justify => "justify"
    CenterContinuous => "centerContinuous"
    Distributed => "distributed"
  }
}

///|
/// 縦の揃え。xlsx の ST_VerticalAlignment。
#derive(Eq, Debug)
pub(all) enum VAlign {
  Top
  Center
  /// Excel の既定
  Bottom
  /// 折り返した行を上から下へ広げる
  Justify
  /// 折り返した行を上から下へ均等に置く
  Distributed
}

///|
/// `vertical` の属性の値から。知らない綴りは None。
pub fn VAlign::parse(s : StringView) -> VAlign? {
  match s {
    "top" => Some(Top)
    "center" => Some(Center)
    "bottom" => Some(Bottom)
    "justify" => Some(Justify)
    "distributed" => Some(Distributed)
    _ => None
  }
}

///|
/// `vertical` の属性の値（VAlign::parse の逆）。
pub fn VAlign::to_attr(self : VAlign) -> String {
  match self {
    Top => "top"
    Center => "center"
    Bottom => "bottom"
    Justify => "justify"
    Distributed => "distributed"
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
  /// 番号 14 と 22、東アジアの番号の書式と、月と曜日の名前を決めるロケール。読んだ写しと食い違わないよう、
  /// ロケールはここだけに持ち、set_locale で変える。
  priv mut locale : Locale
  /// num_fmt_id ごとに読んだ NumFmt。セルごとに読み直さないための写し。
  priv parsed : Map[Int32, Result[NumFmt, NumFmtError]]
  /// with_num_fmt と with_format で足した書式の番号から、元にした書式の番号へ。元はいつも足す前からあった書式
  /// （足した書式を元にしたときは、その元までたどる）。保存は元の xf を写して、モデルの項目だけを替える
  priv derived : Map[Int32, Int32]
  /// with_format で足したフォントの番号から、元にしたフォントの番号へ。保存は元の `<font>` を写して太字だけを替える
  priv derived_fonts : Map[Int32, Int32]
  /// 読んだ xf ごとの組の番号。モデルが持たない部分（保護、縦の揃え、折り返し）が同じ xf は同じ組。
  /// 足す前に、同じ組の中に同じ中身の xf があればそれを使う（開き直すたびに同じ xf を足して styles.xml が膨らまないため）。
  /// 読み込む側（xlsx）が set_kin で入れる。空なら、どの xf も自分だけの組
  priv mut xf_kin : Array[Int32]
  /// 読んだフォントごとの組の番号。太字のほか（大きさ、名前、下線など）が同じフォントは同じ組
  priv mut font_kin : Array[Int32]
  /// with_format で足した罫線の番号から、元にした罫線の番号へ。保存は元の `<border>` を写して 4 辺だけを替える
  priv derived_borders : Map[Int32, Int32]
  /// 読んだ罫線ごとの組の番号。4 辺のほか（斜線、diagonalUp など、モデルが持たない部分）が同じ罫線は同じ組
  priv mut border_kin : Array[Int32]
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
    derived_fonts: Map([]),
    xf_kin: [],
    font_kin: [],
    derived_borders: Map([]),
    border_kin: [],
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
/// - 東アジアの組み込みの番号（27〜36、50〜81）は、styles.xml に書かれずに使われることがある。
///   地域が表を持たない番号は Err(Unsupported)
pub fn StyleTable::num_fmt_of(
  self : StyleTable,
  style : Int32,
) -> Result[NumFmt, NumFmtError] {
  guard self.checked(style) is Some(checked) else {
    return Err(Invalid("書式の番号 \{style} が cellXfs に無い"))
  }
  let id = self.cell_formats[checked.value].num_fmt_id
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
/// ロケールを変える。番号 14 と 22、東アジアの番号の書式が変わるので、読んだ写しを捨てる。
pub fn StyleTable::set_locale(self : StyleTable, locale : Locale) -> Unit {
  self.locale = locale
  self.parsed.clear()
}

///|
/// 書式 style の表示の形式だけを num_fmt_id に替えた書式の番号。with_format と同じく足す。
/// cell_formats に無い style は 0 番を元にする。
pub fn StyleTable::with_num_fmt(
  self : StyleTable,
  style : Int32,
  num_fmt_id : Int32,
) -> StyleId {
  let cur = self.in_table(style)
  // 写すのは今の書式（with_format で足した太字や塗りを残す）、覚える元は開いたときの書式
  {
    value: self.add_derived(self.base_of(cur), {
      ..self.cell_formats[cur],
      num_fmt_id,
    }),
  }
}

///|
/// 塗りの替え方。足せる塗りは単色だけなので、Fill（模様とグラデーションも持つ）と分ける。
#derive(Eq, Debug)
pub(all) enum FillPatch {
  /// 塗りを外す（patternType="none"）
  ClearFill
  /// 単色で塗る
  SolidFill(Color)
}

///|
pub fn FillPatch::to_fill(self : FillPatch) -> Fill {
  match self {
    ClearFill => NoFill
    SolidFill(c) => Solid(c)
  }
}

///|
/// 書式の一部を替える指定。None の項目は替えない。
#derive(Eq, Debug)
pub(all) struct FormatPatch {
  /// 表示の形式（`0.00`、`yyyy/mm/dd` の文字か、組み込みの番号）
  num_fmt : NumFmtSpec?
  bold : Bool?
  /// 斜体。書式の口の本文（@view.FormatBody の JSON）には載せない。人と CLI に斜体を付ける操作を出さず、
  /// 斜体を外すのは xcel check の直しだけにするため（hitomi-41e7 と合意、2026-12-09）
  italic : Bool?
  fill : FillPatch?
  horizontal : HAlign?
  vertical : VAlign?
  /// 折り返す（wrapText）か
  wrap : Bool?
  /// 文字の色
  font_color : FontColorPatch?
  /// 下線を付けるか外すか。付けるとき、元のフォントに下線があればその種類を保ち、無ければ一本線（Single）にする
  underline : Bool?
}

///|
/// どの項目も替えない指定。
pub fn FormatPatch::none() -> FormatPatch {
  {
    num_fmt: None,
    bold: None,
    italic: None,
    fill: None,
    horizontal: None,
    vertical: None,
    wrap: None,
    font_color: None,
    underline: None,
  }
}

///|
/// 書式 style の、patch に書いた項目だけを替えた書式の番号。何も変わらなければ style（表に無ければ 0）を返す。
/// - 表示の形式は、言語に依らない組み込みの番号か numFmts に同じ文字があればその番号、無ければ 164 以上の空いた番号に足す
/// - 太字と斜体は、読んだフォントのうち同じ組（set_kin）で同じ中身のものがあればそれ、無ければ元のフォントを写して太字と斜体だけ替えたフォントを足す
/// - 塗りは、同じ値の塗りが表にあればそれを使い、無ければ足す
/// - 罫線は、border（セルごとの辺の替え方。範囲の操作は border_patches で開いてから渡す）を今の罫線に当て、
///   border_with で番号を決める
/// - 書式は、読んだ書式のうち元と同じ組で同じ中身のもの、同じ元から前に足したものの順に探し、無ければ足す（with_num_fmt と同じ）
///
/// 断らない。表示の形式の文字は、patch を作った StyleTable::resolve_patch が確かめて番号に決めてある。
pub fn StyleTable::with_checked(
  self : StyleTable,
  style : Int32,
  patch : CheckedPatch,
  border? : BorderPatch,
) -> StyleId {
  let cur_style = self.in_table(style)
  let cur = self.cell_formats[cur_style]
  let num_fmt_id = patch.num_fmt_id.unwrap_or(cur.num_fmt_id)
  let patch = patch.patch
  let font_id = self.font_with(
    cur.font_id,
    bold=patch.bold,
    italic=patch.italic,
    color=patch.font_color,
    underline=patch.underline,
  )
  let fill_id = match patch.fill {
    Some(f) => self.fill_id_for(f.to_fill())
    None => cur.fill_id
  }
  let border_id = match border {
    Some(b) => self.border_with(cur.border_id, b)
    None => cur.border_id
  }
  let next : CellFormat = {
    num_fmt_id,
    font_id,
    fill_id,
    border_id,
    horizontal: patch.horizontal.unwrap_or(cur.horizontal),
    vertical: patch.vertical.unwrap_or(cur.vertical),
    wrap: patch.wrap.unwrap_or(cur.wrap),
  }
  if next == cur {
    return { value: cur_style, }
  }
  { value: self.add_derived(self.base_of(cur_style), next), }
}

///|
/// 確かめた書式の変え方。FormatPatch の写しで、表示の形式を番号まで決めてある。StyleTable::resolve_patch だけが作り、
/// 作った表でだけ使う（番号はその表の numFmts の番号）。ほかの表の with_checked に渡すと型検査を通り、その表の同じ番号の
/// 別の表示の形式が当たる。
pub struct CheckedPatch {
  priv patch : FormatPatch
  /// 表示の形式の番号。patch が表示の形式を替えなければ None
  priv num_fmt_id : Int32?
}

///|
/// どの項目も替えない確かめた変え方（FormatPatch::none の写し）。どの表でも使える。
pub fn CheckedPatch::none() -> CheckedPatch {
  { patch: FormatPatch::none(), num_fmt_id: None, }
}

///|
/// patch の表示の形式を確かめ、番号に決める。文字が読めないか番号が無ければ Err で、何も足さない。
/// 通れば、文字の形式は 164 以上の空いた番号を numFmts に足すことがある（num_fmt_id_of）。呼ぶ側は、ほかの断りうる確かめ
/// （番地の範囲など）を先に済ませる。後で断ると、使われない numFmt が表に残る。
pub fn StyleTable::resolve_patch(
  self : StyleTable,
  patch : FormatPatch,
) -> Result[CheckedPatch, NumFmtError] {
  let num_fmt_id = match patch.num_fmt {
    Some(spec) =>
      match self.num_fmt_id_of(spec) {
        Ok(id) => Some(id)
        Err(e) => return Err(e)
      }
    None => None
  }
  Ok({ patch, num_fmt_id, })
}

///|
/// resolve_patch と with_checked を続けて当てる。いくつものセルに同じ patch を当てるなら、resolve_patch を 1 回だけ呼び、
/// with_checked をセルごとに呼ぶ（サーバーの書式の口）。
pub fn StyleTable::with_format(
  self : StyleTable,
  style : Int32,
  patch : FormatPatch,
  border? : BorderPatch,
) -> Result[StyleId, NumFmtError] {
  match self.resolve_patch(patch) {
    Ok(p) => Ok(self.with_checked(style, p, border?))
    Err(e) => Err(e)
  }
}

///|
/// 書式の表（cellXfs）にあると確かめた書式の番号。表にある番号を確かめる StyleTable::checked と、表に書式を足す関数
/// （with_checked、with_format、with_num_fmt）だけが作る（pub struct は外のパッケージで組めない）。型で守るのは
/// Sheet::set_style と set_styles だけで、Cell::new の style（Int32）を通す道（Sheet::set、Calc::set_cell）は守らない。
/// その道で外から届いた番号を書く @view.plan_write は、checked を通す。
/// 作った後も表にあるのは、cell_formats が縮まない（読み込みのときだけ作り直す）ことに頼る。
/// WHY: 表に無い番号のセルを保存すると、Excel が修復を求めるファイルになる。番号を書く口ごとに確かめを写すと、書き忘れた口が通る
/// Cell の style の欄と Cell::new は Int32 のまま（読む所と組み立てのテストが多い。xlsx を読むときは読んだ表の番号を写す）。
#derive(Eq, Debug)
pub struct StyleId {
  value : Int32
}

///|
/// n が書式の表にあれば、その StyleId。無ければ None。
pub fn StyleTable::checked(self : StyleTable, n : Int32) -> StyleId? {
  if n >= 0 && n < self.cell_formats.length() {
    Some({ value: n, })
  } else {
    None
  }
}

///|
/// style の表示の形式が標準（numFmtId 0）か。表に無い番号も標準とする（形式を持たない）。
/// Excel と同じく、打った形が表す形式（日付、%、通貨など）は、表示の形式が標準のセルにだけ当てる。
pub fn StyleTable::is_general(self : StyleTable, style : Int32) -> Bool {
  match self.cell_formats.get(style) {
    Some(f) => f.num_fmt_id == 0
    None => true
  }
}

///|
/// style が折り返しを持つか。表に無い番号は持たない。
pub fn StyleTable::wraps(self : StyleTable, style : Int32) -> Bool {
  self.cell_formats.get(style) is Some({ wrap: true, .. })
}

///|
/// 書式の番号。表に無い番号（xlsx のセルの s が cellXfs の外を指す）は 0 番として扱う。
pub fn StyleTable::in_table(self : StyleTable, style : Int32) -> Int32 {
  match self.checked(style) {
    Some(id) => id.value
    None => 0
  }
}

///|
/// 足した書式なら元にした書式、ほかはそのまま。表に無い番号は 0。
fn StyleTable::base_of(self : StyleTable, style : Int32) -> Int32 {
  let style = self.in_table(style)
  self.derived.get(style).unwrap_or(style)
}

///|
/// 読んだ xf、フォント、罫線の組の番号を入れる。xfs、fonts、borders は、読んだ順の各項目の組の番号（同じ番号は同じ組）。
pub fn StyleTable::set_kin(
  self : StyleTable,
  xfs~ : Array[Int32],
  fonts~ : Array[Int32],
  borders~ : Array[Int32] = [],
) -> Unit {
  self.xf_kin = xfs
  self.font_kin = fonts
  self.border_kin = borders
}

///|
/// 読んだ項目 a と b が同じ組か。組の番号の無い項目は、自分だけの組。
fn same_kin(kin : Array[Int32], a : Int32, b : Int32) -> Bool {
  match (kin.get(a), kin.get(b)) {
    (Some(x), Some(y)) => x == y
    _ => a == b
  }
}

///|
/// base を元にした書式 f の番号。読んだ書式のうち base と同じ組で f と同じもの、同じ元から前に足したものの順に探し、
/// 無ければ後ろに足す。
fn StyleTable::add_derived(
  self : StyleTable,
  base : Int32,
  f : CellFormat,
) -> Int32 {
  for i, g in self.cell_formats {
    if g == f && !self.derived.contains(i) && same_kin(self.xf_kin, i, base) {
      return i
    }
  }
  for i, b in self.derived {
    if b == base && self.cell_formats[i] == f {
      return i
    }
  }
  let i = self.cell_formats.length()
  self.cell_formats.push(f)
  self.derived.set(i, base)
  i
}

///|
/// 表示の形式の指定。書き込み（打った形の形式、書式の帯）が運ぶ。
#derive(Eq, Debug)
pub(all) enum NumFmtSpec {
  /// 組み込みの番号か numFmts の番号。14（日付）と 22 のように、言語で文字の変わる組み込みを運ぶのに使う
  Builtin(Int32)
  /// 書式の文字（`"$"#,##0`、`0.00`）
  Code(String)
}

///|
/// 指定を JSON にする。番号は数、文字は文字。
pub fn NumFmtSpec::to_json(self : NumFmtSpec) -> Json {
  match self {
    Builtin(n) => Json::number(n.to_double())
    Code(c) => Json::string(c)
  }
}

///|
/// JSON の数（0 以上の整数）を番号に、文字を書式の文字にする。書式として読めるかは見ない（num_fmt_id_of が見る）。
pub fn NumFmtSpec::from_json(j : Json) -> NumFmtSpec? {
  match j {
    Number(n, ..) if n >= 0.0 && n == n.floor() && n < 65536.0 =>
      Some(Builtin(n.to_int()))
    String(c) => Some(Code(c))
    _ => None
  }
}

///|
/// 指定の書式の文字。番号が組み込みにも numFmts にも無ければ None。
pub fn StyleTable::num_fmt_spec_code(
  self : StyleTable,
  spec : NumFmtSpec,
) -> String? {
  match spec {
    Builtin(id) => self.num_fmt_code(id)
    Code(c) => Some(c)
  }
}

///|
/// 指定の番号（numFmtId）。番号は、組み込みにも numFmts にも無ければ Err（書くと Excel が修復を求めうるため）。
/// 文字は、読めなければ Err（何も足さない）。読めれば num_fmt_id_for で番号にする（無ければ numFmts に足す）。
pub fn StyleTable::num_fmt_id_of(
  self : StyleTable,
  spec : NumFmtSpec,
) -> Result[Int32, NumFmtError] {
  if self.check_num_fmt(spec) is Err(e) {
    return Err(e)
  }
  match spec {
    Builtin(id) => Ok(id)
    Code(code) => Ok(self.num_fmt_id_for(code))
  }
}

///|
/// 指定を当てられるか（num_fmt_id_of が Err にするか）を、表を変えずに見る。
pub fn StyleTable::check_num_fmt(
  self : StyleTable,
  spec : NumFmtSpec,
) -> Result[Unit, NumFmtError] {
  match spec {
    // 地域の表（東アジアの番号）は見ない。同じ指定が手元の地域で通ったり断られたりせず、
    // numFmts に書かれずに残る番号を、ほかの地域の Excel が別の形式で出すのを避ける
    Builtin(id) =>
      if self.num_fmts.get(id) is Some(_) || builtin_numfmt(id) is Some(_) {
        Ok(())
      } else {
        Err(
          Invalid(
            "表示の形式の番号 \{id} は組み込みにも numFmts にも無い",
          ),
        )
      }
    Code(code) => NumFmt::parse(code).map(_ => ())
  }
}

///|
/// 表示の形式の文字の番号。言語に依らない組み込みの番号か、numFmts の同じ文字。無ければ 164 以上の空いた番号に足す。
fn StyleTable::num_fmt_id_for(self : StyleTable, code : String) -> Int32 {
  // 14、22 と通貨（5〜8）はロケールで文字が変わるので、組み込みとして使わない
  for id in [0, 1, 2, 3, 4, 9, 10, 11, 12, 13, 20, 21, 45, 46, 47, 48, 49] {
    if self.num_fmts.get(id) is None && builtin_numfmt(id) == Some(code) {
      return id
    }
  }
  let mut next = 164
  for id, c in self.num_fmts {
    if c == code {
      return id
    }
    if id >= next {
      next = id + 1
    }
  }
  self.set_num_fmt(next, code)
  next
}

///|
/// フォント font_id の太字、斜体、文字の色、下線だけを替えたフォントの番号（None の項目は替えない）。
/// 下線を付けるとき、今のフォントに下線があればその種類（二重線など）を保ち、無ければ一本線にする。
fn StyleTable::font_with(
  self : StyleTable,
  font_id : Int32,
  bold~ : Bool?,
  italic~ : Bool?,
  color~ : FontColorPatch?,
  underline~ : Bool?,
) -> Int32 {
  if bold is None && italic is None && color is None && underline is None {
    return font_id
  }
  let id = if font_id >= 0 && font_id < self.fonts.length() {
    font_id
  } else {
    0
  }
  let cur = self.fonts[id]
  let f : Font = {
    bold: bold.unwrap_or(cur.bold),
    italic: italic.unwrap_or(cur.italic),
    color: match color {
      None => cur.color
      Some(AutoColor) => None
      Some(SetColor(c)) => Some(c)
    },
    underline: match underline {
      None => cur.underline
      Some(false) => None
      Some(true) =>
        match cur.underline {
          Some(u) => Some(u)
          None => Some(Single)
        }
    },
  }
  if f == cur {
    return id
  }
  let base = self.derived_fonts.get(id).unwrap_or(id)
  for i, g in self.fonts {
    if g == f &&
      !self.derived_fonts.contains(i) &&
      same_kin(self.font_kin, i, base) {
      return i
    }
  }
  for i, b in self.derived_fonts {
    if b == base && self.fonts[i] == f {
      return i
    }
  }
  let i = self.fonts.length()
  self.fonts.push(f)
  self.derived_fonts.set(i, base)
  i
}

///|
/// 塗り f の番号。表に同じ値の塗りがあればそれ、無ければ後ろに足す。
fn StyleTable::fill_id_for(self : StyleTable, f : Fill) -> Int32 {
  match self.fills.search(f) {
    Some(i) => i
    None => {
      self.fills.push(f)
      self.fills.length() - 1
    }
  }
}

///|
/// 罫線 border_id に替え方 patch を当てた罫線の番号。font_with と同じく、読んだ罫線のうち同じ組（set_kin）で
/// 同じ 4 辺のもの、同じ元から前に足したものの順に探し、無ければ元の罫線を元にして後ろに足す（元の罫線は書き換えない）。
/// 組で探すのは、モデルが持たない斜線などを持つ罫線を、4 辺が同じだけで選ばないため。
/// 表に無い番号（xf の borderId が borders の外）は 0 番として扱う。
fn StyleTable::border_with(
  self : StyleTable,
  border_id : Int32,
  patch : BorderPatch,
) -> Int32 {
  let id = if border_id >= 0 && border_id < self.borders.length() {
    border_id
  } else {
    0
  }
  let b = patch.apply(self.borders[id])
  if b == self.borders[id] {
    return id
  }
  let base = self.derived_borders.get(id).unwrap_or(id)
  for i, g in self.borders {
    if g == b &&
      !self.derived_borders.contains(i) &&
      same_kin(self.border_kin, i, base) {
      return i
    }
  }
  for i, x in self.derived_borders {
    if x == base && self.borders[i] == b {
      return i
    }
  }
  let i = self.borders.length()
  self.borders.push(b)
  self.derived_borders.set(i, base)
  i
}

///|
/// with_format で足した罫線なら、元にした罫線の番号。
pub fn StyleTable::border_derived_from(
  self : StyleTable,
  border : Int32,
) -> Int32? {
  self.derived_borders.get(border)
}

///|
/// with_num_fmt と with_format で足した書式なら、元にした書式の番号。
pub fn StyleTable::derived_from(self : StyleTable, style : Int32) -> Int32? {
  self.derived.get(style)
}

///|
/// with_format で足したフォントなら、元にしたフォントの番号。
pub fn StyleTable::font_derived_from(self : StyleTable, font : Int32) -> Int32? {
  self.derived_fonts.get(font)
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

///|
/// 番号 reuse_from から後ろの dxf のうち、中身が d と同じものの番号。
/// reuse_from より前（ファイルから読んだ dxf）は比べない。DiffFormat は 5 つの項目しか持たず、罫線や下線を
/// 読み落とすので、同じに見えても違う書式のことがある。
pub fn StyleTable::find_dxf(
  self : StyleTable,
  d : DiffFormat,
  reuse_from~ : Int32,
) -> Int32? {
  for i in reuse_from..<self.dxfs.length() {
    if self.dxfs[i] == d {
      return Some(i)
    }
  }
  None
}

///|
/// 条件付き書式の書式の番号。find_dxf で見つかればその番号、無ければ後ろに足す（保存は styles.xml の dxfs の
/// 後ろに足し、元の dxf を書き換えない）。
pub fn StyleTable::with_dxf(
  self : StyleTable,
  d : DiffFormat,
  reuse_from~ : Int32,
) -> Int32 {
  match self.find_dxf(d, reuse_from~) {
    Some(i) => i
    None => {
      self.dxfs.push(d)
      self.dxfs.length() - 1
    }
  }
}
