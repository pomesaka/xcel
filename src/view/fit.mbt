///|
/// 行の高さと列の幅を中身に合わせる決まり。文字を描く行に分け、行の数から高さを出し、画面のピクセルと xlsx の大きさを換算する。
/// 画面（web/）とサーバー（`POST /api/rows/fit`）が同じ関数を通し、違うのは文字の幅の測り方（measure）だけにする。
/// 画面は canvas で字形を測り、サーバーは字形を測れないので estimate_px で見積もる。

///|
/// セルの文字の大きさ（CSS ピクセル）。列の幅の換算（col_px）は数字の幅を 7 ピクセル（Calibri 11）とするので、
/// Hiragino Sans の数字がそれに近くなる大きさにした（11px で 7.4、12px で 8.1）。
/// 大きくすると、Excel で収まる日付が ### になる。
pub let font_px : Double = 11.0

///|
/// セルの左右の余白（CSS ピクセル）。列の幅の換算（col_px）が左右で 5 ピクセルを余白にとるのに合わせる。
pub let cell_pad : Double = 2.5

///|
/// 折り返した行の間隔（CSS ピクセル）。文字の大きさ（font_px）に行間を足したもの。
/// FIXME: Excel の 11 ポイントの字の 1 行より低い。シートの既定の行の高さを 1 行にするかは docs/design/book-lint-and-fit.md の未決の点
pub let wrap_line_h : Double = 14.0

///|
/// 行の高さ（ポイント）をピクセルに（96 dpi）。15 ポイントは 20 ピクセル。
pub fn row_px(points : Double) -> Double {
  (points * 96.0 / 72.0).round()
}

///|
/// Excel の列の幅（文字の幅を単位）をピクセルに。Calibri 11 の数字の幅 7 ピクセルと、左右の余白 5 ピクセル。
/// 幅 8.43 は 64 ピクセルになる。
pub fn col_px(width : Double) -> Double {
  (width * 7.0 + 5.0).floor()
}

///|
/// 列の幅の既定（文字の幅）。シートが既定の幅を書いていないときの Excel の幅。
pub let default_col_width : Double = 8.43

///|
/// 画面のピクセルから、サーバーに送る列の幅（文字の幅）。col_px に戻すと同じピクセルになるよう、1/256 の単位で切り上げる。
pub fn col_width_of_px(px : Double) -> Double {
  let w = ((px - 5.0) / 7.0 * 256.0).ceil() / 256.0
  @cmp.minimum(size_limit(Cols), @cmp.maximum(1.0 / 256.0, w))
}

///|
/// 画面のピクセルから、サーバーに送る行の高さ（ポイント、96 dpi）。ピクセルに戻すと同じピクセルになる。
pub fn row_height_of_px(px : Double) -> Double {
  @cmp.minimum(size_limit(Rows), @cmp.maximum(0.75, px * 0.75))
}

///|
/// n 行に分けて描く文字に要る行の高さ（CSS ピクセル）。1 行ごとに wrap_line_h と、上下に 3 ピクセルずつ足す（1 行なら既定の
/// 20 ピクセル。画面の wrap_baseline がどの縦の揃えでも n 行を全部描ける高さ）。
pub fn wrap_rows_px(n : Int32) -> Double {
  n.to_double() * wrap_line_h + 6.0
}

///|
/// text を描く行に分ける。改行で段に分け、段ごとに avail の幅に収まるだけの文字を 1 行にする。
/// 収まらない所に語の後ろの空白があれば、最後のその空白で分け、無ければ文字の境で分ける
/// （日本語の文は空白が無いので、文字の境で分ける）。1 文字でも avail を超えるときは、その 1 文字を 1 行にする。
/// 折り返した所の空白（語の後ろに続く空白）は、幅を超えても前の行の末尾にぶら下げ、描く行からは外す。次の行の頭にも回さない
/// （ブラウザの CSS の折り返しと同じ。Excel は未確認）。回すと、空白 1 字だけの行ができるか、次の行が空白から始まる。
/// 残すと、右揃えと中央揃えの行が空白の分だけ左へずれる。段の頭の空白（字下げ）と段の末尾の空白は、書き手の文字として残し、
/// 段の頭の空白では分けない。
/// measure は文字列の描いた幅。
/// FIXME: 全角の空白（U+3000）は空白として扱わず、ふつうの字として行の頭にも来る。Excel の扱いは確かめていない
/// FIXME: Excel の行の分け方（禁則、句読点の扱い）は Microsoft の文書で確かめていない
pub fn wrap_lines(
  text : String,
  avail : Double,
  measure : (String) -> Double,
) -> Array[String] {
  let out = []
  for para in text.split("\n") {
    let chars = para.to_array()
    // 今の行（cur）の中で、語の後ろの空白の続きの終わりの位置。無ければ -1
    let mut last_space = -1
    // 今の行に空白でない字があるか。段の頭の空白の後ろでは分けない
    let mut has_word = false
    let cur : Array[Char] = []
    for ch in chars {
      cur.push(ch)
      if ch == ' ' {
        if has_word {
          last_space = cur.length()
        }
        continue
      }
      if has_word && measure(String::from_array(cur)) > avail {
        cur.pop() |> ignore
        if last_space > 0 && last_space < cur.length() {
          // 空白の後ろで分け、空白は描く行から外し、残りを次の行へ
          out.push(trim_spaces_end(cur[:last_space]))
          let rest = cur[last_space:].to_owned()
          cur.clear()
          cur.push_iter(rest.iter())
        } else {
          out.push(trim_spaces_end(cur[:]))
          cur.clear()
        }
        cur.push(ch)
        // 次の行に送ったのは最後の空白より後ろの文字と ch で、空白を含まない
        last_space = -1
      }
      has_word = true
    }
    out.push(String::from_array(cur))
  }
  out
}

///|
/// 末尾の半角の空白を除いた文字列。
fn trim_spaces_end(chars : ArrayView[Char]) -> String {
  let mut n = chars.length()
  while n > 0 && chars[n - 1] == ' ' {
    n -= 1
  }
  String::from_array(chars[:n].to_owned())
}

///|
/// 1 つのセルの文字を、改行で分けた段落ごとに折り返したときの、一番多い段落の行の数。折り返さないセル（wrap が偽）は 1。
/// too-many-lines が数える（改行は書き手の区切りとみなす）。
pub fn paragraph_lines(
  text : String,
  wrap : Bool,
  avail : Double,
  measure : (String) -> Double,
) -> Int32 {
  guard wrap else { return 1 }
  let mut n = 0
  for para in text.split("\n") {
    n = @cmp.maximum(n, wrap_lines(para.to_owned(), avail, measure).length())
  }
  n
}

///|
/// 書式が折り返し（wrap）を持つセルを、行に分けて描くか。数は Excel と同じく折り返さない（列に収まらない数は ### で見せる）。
/// 画面の描画と「高さを中身に合わせる」、サーバーの fit が同じこの決まりを通す。
pub fn drawn_wrapped(wrap~ : Bool, number~ : Bool) -> Bool {
  wrap && !number
}

///|
/// 1 つのセルの文字を描く行の数。折り返すセル（wrap）は wrap_lines で avail の幅に分けた数、折り返さないセルは改行があっても 1。
/// 改行を含む文字には、書くときにサーバーが折り返しを当てる（write_plan）。
pub fn cell_lines(
  text : String,
  wrap : Bool,
  avail : Double,
  measure : (String) -> Double,
) -> Int32 {
  if wrap {
    wrap_lines(text, avail, measure).length()
  } else {
    1
  }
}

///|
/// 1 つの行のセル（文字、折り返すか、文字を置ける幅、そのセルの書体で文字の幅を測る関数）から、一番多い描く行の数（cell_lines）。
/// セルが無ければ 0。
pub fn fit_row_lines(
  cells : Array[(String, Bool, Double, (String) -> Double)],
) -> Int32 {
  let mut n = 0
  for cell in cells {
    let (text, wrap, avail, measure) = cell
    n = @cmp.maximum(n, cell_lines(text, wrap, avail, measure))
  }
  n
}

///|
/// 行 row の中身の高さの範囲。lines は行の中で一番多い、描く行の数（fit_row_lines）、written は今書かれた高さ（ポイント。既定なら
/// None）。1 行までなら既定の高さ（null）に戻し、2 行からは中身に合わせた高さ（fit）で書く。expect に今の高さを付けるので、
/// サーバーは手で決めた高さ（Custom）の行も書き、中身に合わせた高さに変える（Excel の中身に合わせると同じ）。
/// 今の高さが後から変わっていれば、サーバーは書かずに skipped に返す。
pub fn fit_row_span(row : Int32, lines : Int32, written : Double?) -> SizeSpan {
  let to : SizeTo = if lines <= 1 {
    { size: None, expect: Some(written), fit: false, }
  } else {
    {
      size: Some(row_height_of_px(wrap_rows_px(lines))),
      expect: Some(written),
      fit: true,
    }
  }
  { at: row, count: 1, to, }
}

///|
/// 文字の太さ。見積もり（estimate_px）が字の幅の表を選ぶのに使う。斜体は、同じ太さの表に含めて測る。
#derive(Eq, Debug)
pub(all) enum FontWeight {
  Regular
  Bold
}

///|
/// 文字列を画面の書体（font_px の Hiragino Sans）の太さ weight で描いた幅の見積もり（CSS ピクセル）。字ごとの幅の和。
/// 守る決まり: 画面の canvas の measureText の幅より狭くしない。狭いと行の数を少なく数え、行が低すぎて文字が切れる。
/// 字の幅は、macOS の Chrome の canvas で、太さごとに、立てた字と斜体の 2 つの書体で測った広い方
/// （2026-12-16。測った文字列と幅は fit_test.mbt の canvas_widths）。字を並べたときの詰め（カーニング、続く約物の詰め）で、
/// 並べた幅は和より狭くなることがある（canvas_widths の AVAV の並びと、括弧の続く文）。広くなる並びは、測った文字列には無かった。
pub fn estimate_px(text : String, weight : FontWeight) -> Double {
  let (ascii, latin1) = match weight {
    Regular => (ascii_regular_px, latin1_regular_px)
    Bold => (ascii_bold_px, latin1_bold_px)
  }
  let mut w = 0.0
  for ch in text {
    let c = ch.to_int()
    w += if c >= 0x20 && c < 0x7f {
      ascii[c - 0x20]
    } else if c >= 0xa0 && c <= 0xff {
      latin1[c - 0xa0]
    } else {
      char_px(c)
    }
  }
  w
}

///|
/// ASCII とラテン文字の補助の外の 1 字の幅の見積もり。太さで変えない（太字の幅で数える）。半角カナは 5.5、canvas で font_px を超えなかった
/// 組（full_width）は font_px、ほかの字（ギリシャ文字、絵文字、ハングルなど）は、測った中で一番広い記号（17.7）を上回る 18。
fn char_px(c : Int32) -> Double {
  if c >= 0xff61 && c <= 0xff9f {
    5.5
  } else if full_width(c) {
    font_px
  } else {
    18.0
  }
}

///|
/// canvas で、どの書体でも font_px を超えなかった字の組。1 字ずつ測り、組の中の全部の字が font_px 以下のものだけを入れた（2026-12-16）。
/// 一般の句読点（※、′ を含む。U+2031 と U+2047 は除く。組の頭の空白の類と幅 0 の字（U+2000〜U+200F）、行と段落の区切り
/// （U+2028、U+2029）も、広く数える側なので同じ 11 と数える）、文字の形の記号（℃、№）、
/// ローマ数字、矢印（⇪ を除く）、数学の記号、罫線と図形（◽ と ◾ を除く）、☆★ の組、囲み文字、CJK の記号と句読点（U+302E〜U+3030
/// を除く。16〜18 ピクセルある）、かな、CJK の漢字と互換漢字、全角の英数と記号。
fn full_width(c : Int32) -> Bool {
  (c >= 0x2000 && c <= 0x2030) ||
  (c >= 0x2032 && c <= 0x2046) ||
  (c >= 0x2100 && c <= 0x2121) ||
  (c >= 0x2150 && c <= 0x217f) ||
  (c >= 0x2190 && c <= 0x21e9) ||
  (c >= 0x2200 && c <= 0x222f) ||
  (c >= 0x2460 && c <= 0x25fc) ||
  (c >= 0x2600 && c <= 0x2613) ||
  (c >= 0x2e80 && c <= 0x2fff) ||
  (c >= 0x3000 && c <= 0x302d) ||
  (c >= 0x3031 && c <= 0x30ff) ||
  (c >= 0x3100 && c <= 0x33ff) ||
  (c >= 0x3400 && c <= 0x4dbf) ||
  (c >= 0x4e00 && c <= 0x9fff) ||
  (c >= 0xf900 && c <= 0xfaff) ||
  (c >= 0xfe30 && c <= 0xfe4f) ||
  (c >= 0xff01 && c <= 0xff60) ||
  (c >= 0xffe0 && c <= 0xffe6) ||
  (c >= 0x20000 && c <= 0x2ffff)
}

///|
/// ASCII の U+0020〜U+007E の幅（CSS ピクセル）。立てた字と斜体で測った広い方を、千分の 1 で切り上げた。
let ascii_regular_px : ReadOnlyArray[Double] = [
  3.663, 3.52, 4.081, 7.425, 7.348, 9.845, 8.965, 2.222, 4.07, 4.07, 3.916, 7.304,
  2.75, 4.103, 2.75, 5.357, 7.403, 7.403, 7.403, 7.403, 7.425, 7.403, 7.403, 7.403,
  7.403, 7.403, 2.75, 2.75, 5.72, 7.304, 5.72, 6.424, 10.054, 8.426, 7.931, 8.426,
  8.481, 7.205, 6.754, 8.404, 8.712, 2.871, 5.852, 8.008, 6.743, 10.527, 8.635, 8.877,
  7.436, 8.877, 8.118, 7.502, 7.304, 8.679, 8.096, 11.231, 8.217, 7.788, 7.469, 3.993,
  5.357, 3.993, 6.039, 5.522, 5.5, 6.512, 7.293, 6.501, 7.293, 6.622, 4.774, 7.183,
  6.963, 2.728, 3.036, 6.556, 2.673, 10.494, 6.974, 7.018, 7.304, 7.304, 4.917, 6.083,
  4.455, 6.974, 6.171, 9.757, 6.149, 6.314, 5.61, 4.015, 4.279, 4.015, 6.182,
]

///|
/// ラテン文字の補助の U+00A0〜U+00FF の幅（CSS ピクセル）。U+00A0 は改行させない空白（NBSP）で、字形は空白と同じ。
/// 測り方と切り上げは ascii_regular_px と同じ。
let latin1_regular_px : ReadOnlyArray[Double] = [
  3.663, 3.52, 6.655, 7.425, 6.314, 7.843, 4.224, 7.249, 5.5, 6.27, 4.477, 5.456,
  7.304, 0.0, 6.27, 5.5, 3.421, 7.304, 4.422, 4.422, 5.5, 6.985, 6.589, 2.75, 8.426,
  4.422, 4.84, 5.456, 9.526, 9.493, 9.867, 6.424, 8.426, 8.426, 8.426, 8.426, 8.426,
  8.426, 11.924, 8.426, 7.205, 7.205, 7.205, 7.205, 2.871, 2.871, 2.871, 2.871, 8.57,
  8.635, 8.877, 8.877, 8.877, 8.877, 8.877, 7.304, 8.877, 8.679, 8.679, 8.679, 8.679,
  7.788, 7.26, 7.007, 6.512, 6.512, 6.512, 6.512, 6.512, 6.512, 10.857, 6.501, 6.622,
  6.622, 6.622, 6.622, 3.432, 3.432, 3.487, 3.201, 7.26, 6.974, 7.018, 7.018, 7.018,
  7.018, 7.018, 7.304, 7.018, 6.974, 6.974, 6.974, 6.974, 6.314, 7.315, 6.314,
]

///|
/// latin1_regular_px の太字。どの字も latin1_regular_px より狭くない。
let latin1_bold_px : ReadOnlyArray[Double] = [
  3.663, 3.916, 7.557, 8.426, 6.754, 8.877, 4.84, 11.0, 11.0, 6.281, 5.115, 6.919,
  7.689, 0.0, 6.281, 5.5, 11.0, 11.0, 4.84, 4.84, 11.0, 7.744, 11.0, 3.157, 8.987,
  4.84, 5.313, 6.919, 10.087, 10.076, 10.45, 7.095, 9.207, 9.207, 9.207, 9.207, 9.207,
  9.207, 13.233, 8.987, 7.766, 7.766, 7.766, 7.766, 3.487, 3.487, 3.487, 3.487, 9.207,
  9.306, 9.449, 9.449, 9.449, 9.449, 9.449, 11.0, 9.417, 9.427, 9.427, 9.427, 9.427,
  8.745, 7.997, 7.425, 7.304, 7.304, 7.304, 7.304, 7.304, 7.304, 11.77, 7.128, 7.271,
  7.271, 7.271, 7.271, 3.861, 3.894, 4.103, 4.081, 7.997, 7.723, 7.601, 7.601, 7.601,
  7.601, 7.601, 11.0, 7.601, 7.723, 7.723, 7.723, 7.723, 7.337, 8.217, 7.337,
]

///|
/// ascii_regular_px の太字。太字と太字の斜体で測った広い方。どの字も ascii_regular_px より狭くない（広さの比は 1.0〜1.32）。
let ascii_bold_px : ReadOnlyArray[Double] = [
  3.663, 3.916, 4.741, 8.261, 8.173, 10.593, 9.812, 2.937, 4.675, 4.675, 4.411, 7.689,
  3.157, 4.862, 3.157, 5.984, 8.151, 8.151, 8.151, 8.151, 8.151, 8.151, 8.151, 8.151,
  8.151, 8.151, 3.157, 3.157, 6.094, 7.689, 6.094, 7.095, 10.494, 9.207, 8.514, 8.987,
  9.13, 7.766, 7.315, 8.954, 9.35, 3.487, 7.007, 8.998, 7.293, 11.066, 9.306, 9.449,
  8.096, 9.449, 8.767, 8.118, 8.129, 9.427, 9.009, 11.902, 9.438, 8.745, 7.986, 4.774,
  5.984, 4.774, 6.787, 5.522, 5.5, 7.304, 8.085, 7.128, 8.085, 7.271, 5.599, 7.843,
  7.723, 3.212, 3.641, 7.579, 3.201, 11.561, 7.723, 7.601, 8.107, 8.107, 5.731, 6.842,
  5.005, 7.723, 7.271, 9.79, 7.26, 7.337, 6.182, 4.818, 4.906, 4.829, 7.051,
]

///|
/// 中身に合わせるときに測る 1 つのセル。文字の値で、表示の形式を当てた後の文字を持つ。
#derive(Eq, Debug)
pub(all) struct LaidCell {
  at : @core.CellRef
  /// 表示の形式を当てた文字（cell_view の text）。空でない
  text : String
  /// 行に分けて描くか（drawn_wrapped。書式の wrapText を持ち、数でない）
  wrap : Bool
  /// 文字を置ける幅（CSS ピクセル）。列の幅のピクセルから左右の余白（cell_pad）を引いたもの
  avail_px : Double
  /// 文字の太さ（font_weight）
  weight : FontWeight
  /// 結合の左上のセルなら、その結合の範囲。avail_px は結合した見える列の幅の和で決める（span_avail_px）
  merge : @core.Range?
}

///|
/// 列 first から last にまたがる文字を置ける幅（CSS ピクセル）。px は列のピクセル（隠した列は 0）。左右の余白（cell_pad）を引く。
/// 結合したセルは結合した列の全部、ほかのセルは自分の列だけ（first == last）を渡す。画面とサーバーが同じこの関数を通す。
pub fn span_avail_px(
  first : Int32,
  last : Int32,
  px : (Int32) -> Double,
) -> Double {
  let mut w = 0.0
  for c in first..<=last {
    w += px(c)
  }
  w - 2.0 * cell_pad
}

///|
/// セルの文字が描かれる最後の列。結合なら結合の右端、ほかは自分の列。
pub fn LaidCell::last_col(self : LaidCell) -> Int32 {
  match self.merge {
    Some(m) => m.end.col
    None => self.at.col
  }
}

///|
/// シートの列 col のピクセル。隠した列は 0。
pub fn visible_col_px(sheet : @core.Sheet, col : Int32) -> Double {
  if sheet.column_hidden(col) {
    0.0
  } else {
    col_px(sheet.column_width(col).unwrap_or(default_col_width))
  }
}

///|
/// 行 rows 行にまたがるセル（結合でなければ 1）を、行の高さを中身に合わせるときに数えるか。1 行のセルだけを数える。
/// WHY NOT 2 行以上の結合: 中身の高さをどの行に配るかが決まらない。
/// FIXME: 2 行以上にまたがる結合の文字が、結合した行の高さの和を超えて縦に切れても、どの規則にも当たらない
pub fn sets_row_height(rows : Int32) -> Bool {
  rows == 1
}

///|
/// 行の高さを中身に合わせるときに数えるセルか（sets_row_height）。
pub fn LaidCell::sets_row_height(self : LaidCell) -> Bool {
  match self.merge {
    Some(m) => sets_row_height(m.end.row - m.start.row + 1)
    None => true
  }
}

///|
/// セルの文字を、そのセルの太さで描いた幅（text_px。一番広い段の幅）。
pub fn LaidCell::px(
  self : LaidCell,
  measure : (String, FontWeight) -> Double,
) -> Double {
  text_px(self.text, t => measure(t, self.weight))
}

///|
/// セルの文字を描く行の数（cell_lines）。そのセルの太さで測る。
pub fn LaidCell::lines(
  self : LaidCell,
  measure : (String, FontWeight) -> Double,
) -> Int32 {
  cell_lines(self.text, self.wrap, self.avail_px, t => measure(t, self.weight))
}

///|
/// 一番多い段落の行の数（paragraph_lines）。そのセルの太さで測る。
pub fn LaidCell::paragraph_lines(
  self : LaidCell,
  measure : (String, FontWeight) -> Double,
) -> Int32 {
  paragraph_lines(self.text, self.wrap, self.avail_px, t => {
    measure(t, self.weight)
  })
}

///|
/// シートの、中身に合わせるときに測るセル。行の高さの fit と、check の表の形の規則が読む。
#derive(Eq, Debug)
pub(all) struct TextLayout {
  sheet : String
  /// 行、列の順
  cells : Array[LaidCell]
}

///|
/// シート sheet の測るセル。within を渡せばその範囲だけを見る（シートの全部のセルをなめない）。
/// 測るのは、表示の文字が空でなく、隠した行と列でなく、結合の中の左上以外でないセル。左上の行か列を隠した結合は測らない。結合の左上のセルは、結合した見える
/// 列の幅の和で測る（merge）。画面の fit_lines と同じ決まり。
pub fn TextLayout::of(
  book : @core.Workbook,
  sheet : @core.Sheet,
  within? : @core.Range,
) -> TextLayout {
  let cells : Iter[(@core.CellRef, @core.Cell)] = match within {
    Some(r) => sheet.cells_within(r).iter()
    None => sheet.content_cells()
  }
  let cf = @core.CfPlan::new(sheet)
  let laid = []
  for p in cells {
    let (at, cell) = p
    let merge = sheet.merge_at(at)
    if sheet.row_hidden(at.row) ||
      sheet.column_hidden(at.col) ||
      (merge is Some(m) && m.start != at) {
      continue
    }
    guard cell_view(book, sheet, at) is Some(v) && v.text != "" else {
      continue
    }
    let c : LaidCell = {
      at,
      text: v.text,
      wrap: drawn_wrapped(
        wrap=book.styles.wraps(cell.style),
        number=cell.value is Number(_),
      ),
      avail_px: 0.0,
      weight: font_weight(book.styles, cf, at, cell.style),
      merge,
    }
    laid.push({
      ..c,
      avail_px: span_avail_px(at.col, c.last_col(), col => {
        visible_col_px(sheet, col)
      }),
    })
  }
  { sheet: sheet.name(), cells: laid, }
}

///|
/// セルの文字の太さ。書式（xf）のフォントが太字か、セルに掛かる条件付き書式の規則のどれかが太字にするなら Bold。
/// 条件付き書式は評価せずに、太字にしうる規則が掛かるだけで Bold と数える。見積もりは画面より狭くしない決まりで、評価には式の
/// 評価器が要るため。
fn font_weight(
  styles : @core.StyleTable,
  cf : @core.CfPlan,
  at : @core.CellRef,
  style : Int32,
) -> FontWeight {
  if look_of(styles, style).font.bold {
    return Bold
  }
  for e in cf.rules_at(at) {
    if e.1.dxf is Some(i) &&
      styles.dxfs.get(i) is Some({ bold: Some(true), .. }) {
      return Bold
    }
  }
  Regular
}

///|
/// 行ごとの、一番多い描く行の数（fit_row_lines）。測るセルのある行だけが入る。measure は文字列とセルの太さから描いた幅。
/// 2 行以上にまたがる結合のセルは数えない（sets_row_height）。
pub fn TextLayout::row_lines(
  self : TextLayout,
  measure : (String, FontWeight) -> Double,
) -> Map[Int32, Int32] {
  let by_row : Map[Int32, Array[(String, Bool, Double, (String) -> Double)]] = Map([],
  )
  for c in self.cells {
    guard c.sets_row_height() else { continue }
    let weight = c.weight
    by_row
    .get_or_init(c.at.row, () => [])
    .push((c.text, c.wrap, c.avail_px, t => measure(t, weight)))
  }
  let out : Map[Int32, Int32] = Map([])
  for p in by_row {
    out[p.0] = fit_row_lines(p.1)
  }
  out
}

///|
/// rows の行を中身に合わせる範囲。行ごとに layout のその行のセルから一番多い描く行の数を数え、fit_row_span にする。
/// written は今書かれた高さ（ポイント。既定なら None）、measure は文字の幅。rows は昇順で重ならない。
pub fn fit_row_spans(
  layout : TextLayout,
  rows : Array[Int32],
  written : (Int32) -> Double?,
  measure : (String, FontWeight) -> Double,
) -> Array[SizeSpan] {
  let lines = layout.row_lines(measure)
  rows.map(r => fit_row_span(r, lines.get(r).unwrap_or(0), written(r)))
}

///|
/// sheet の行 at から count 行を中身に合わせる範囲。隠した行は合わせない（画面の fit_plan と同じ）。今の高さを expect に付ける。
/// 測るのはその行の全部の列のセル（TextLayout::of）。
pub fn fit_rows(
  book : @core.Workbook,
  sheet : @core.Sheet,
  at : Int32,
  count : Int32,
  measure : (String, FontWeight) -> Double,
) -> Array[SizeSpan] {
  let rows = Array::makei(count, k => at + k).filter(r => !sheet.row_hidden(r))
  let within : @core.Range = {
    start: { row: at, col: 0, },
    end: { row: at + count - 1, col: @core.MAX_COLS - 1, },
  }
  fit_row_spans(
    TextLayout::of(book, sheet, within~),
    rows,
    r => sheet.custom_row_height(r),
    measure,
  )
}

///|
/// sheet の列 at から count 列を中身に合わせる範囲。列ごとに、測るセル（TextLayout::of）の表示の文字の一番広い行（text_px）に
/// 左右の余白と書体の違いの余りを足した幅（fit_col_width）にする。隠した列と、文字の無い列は入れない（幅を変えない）。
/// 折り返すセルも、段（改行で分けたもの）の幅で測る（画面の「幅を中身に合わせる」と同じ）。
pub fn fit_cols(
  book : @core.Workbook,
  sheet : @core.Sheet,
  at : Int32,
  count : Int32,
  measure : (String, FontWeight) -> Double,
) -> Array[SizeSpan] {
  let within : @core.Range = {
    start: { row: 0, col: at, },
    end: { row: @core.MAX_ROWS - 1, col: at + count - 1, },
  }
  let widest : Map[Int32, Double] = Map([])
  for c in TextLayout::of(book, sheet, within~).cells {
    // 結合したセルの幅は 1 つの列のものでない
    guard c.merge is None else { continue }
    let w = c.px(measure)
    if w > widest.get(c.at.col).unwrap_or(0.0) {
      widest[c.at.col] = w
    }
  }
  // 隠した列のセルは TextLayout::of が除くので、隠した列は文字の無い列と同じく入らない
  fit_col_spans(
    Array::makei(count, k => (at + k, widest.get(at + k).unwrap_or(0.0))),
  )
}

///|
/// 文字を描いた幅。改行で分けた段のうち、一番広い段の幅（measure）。
pub fn text_px(text : String, measure : (String) -> Double) -> Double {
  let mut w = 0.0
  for para in text.split("\n") {
    w = @cmp.maximum(w, measure(para.to_owned()))
  }
  w
}

///|
/// 列の幅を縮められる最小の大きさ（CSS ピクセル）。画面のドラッグと「幅を中身に合わせる」が使う。
pub let min_col_px : Double = 12.0

///|
/// 幅を中身に合わせるときに、文字の幅に足す余り（CSS ピクセル）。xcel の画面の字形で測った幅ちょうどにすると、ブックを
/// 開く Excel の書体（Calibri、游ゴシックなど）で字が広ければ、末尾が切れるか数が ### になる。
/// 7 は列の幅の 1 単位（Calibri 11 の数字 1 字、col_px）で、半角 1 字ほど。
/// FIXME: Excel で開いたときの字の幅の違いは確かめていない。確かめたらこの値を決め直す
pub let fit_col_slack_px : Double = 7.0

///|
/// 文字の幅の最大 widest（CSS ピクセル）が収まる、サーバーに送る列の幅。描くときと同じ左右の余白と、書体の違いの余り
/// （fit_col_slack_px）を足すので、数も # にならない。文字が無ければ（widest が 0）None で、幅を変えない。
/// 幅を中身に合わせる所（col-width … fit、画面の「幅を中身に合わせる」、column-too-wide の上限の数の幅、text-clipped の
/// 広げる幅）は、どれもこの関数を通す。
pub fn fit_col_width(widest : Double) -> Double? {
  if widest <= 0.0 {
    return None
  }
  Some(
    col_width_of_px(
      @cmp.maximum(
        min_col_px,
        (widest + 2.0 * cell_pad + fit_col_slack_px).ceil(),
      ),
    ),
  )
}

///|
/// 列ごとの一番広い文字の幅（列, CSS ピクセル）から、送る範囲。文字の無い列（幅 0）は入れない。
pub fn fit_col_spans(widest : Array[(Int32, Double)]) -> Array[SizeSpan] {
  widest.filter_map(w => {
    fit_col_width(w.1).map(px => {
      at: w.0,
      count: 1,
      to: { size: Some(px), expect: None, fit: false, },
    })
  })
}

///|
/// POST /api/rows/fit と /api/cols/fit の本文。`{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "base"?: 読んだ版}`。
/// サーバーが文字を estimate_px で見積もり、fit_rows か fit_cols の範囲を POST /api/rows/height と /api/cols/width と同じ決まりで書く。
#derive(Eq, Debug)
pub(all) struct FitBody {
  sheet : String
  at : Int32
  count : Int32
  base : Int32?
}

///|
pub fn parse_fit_body(j : Json, axis : @core.Axis) -> Result[FitBody, String] {
  match parse_line_span(j, axis) {
    Ok((_, s)) =>
      Ok({ sheet: s.sheet, at: s.at, count: s.count, base: s.base, })
    Err(m) => Err(m)
  }
}

///|
pub fn FitBody::to_json(self : FitBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::number(self.at.to_double()),
    "count": Json::number(self.count.to_double()),
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}
