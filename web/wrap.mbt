///|
/// 折り返すセル（xf の wrapText、塊の FLAG_WRAP）の文字を、描く行に分ける決まり。DOM に触れない。

///|
/// 折り返した行の間隔（CSS ピクセル）。文字の大きさ（font_px）に行間を足したもの。
let wrap_line_h = 14.0

///|
/// text を描く行に分ける。改行で段に分け、段ごとに avail の幅に収まるだけの文字を 1 行にする。
/// 収まらない所に空白があれば、最後の空白の後ろで分け（空白は前の行の末尾に残す）、無ければ文字の境で分ける
/// （日本語の文は空白が無いので、文字の境で分ける）。1 文字でも avail を超えるときは、その 1 文字を 1 行にする。
/// measure は文字列の描いた幅。
/// FIXME: Excel の行の分け方（禁則、句読点の扱い）は Microsoft の文書で確かめていない
fn wrap_lines(
  text : String,
  avail : Double,
  measure : (String) -> Double,
) -> Array[String] {
  let out = []
  for para in text.split("\n") {
    let chars = para.to_array()
    // 今の行（cur）の中で、最後の空白の後ろの位置。無ければ -1
    let mut last_space = -1
    let cur : Array[Char] = []
    for ch in chars {
      cur.push(ch)
      if cur.length() > 1 && measure(String::from_array(cur)) > avail {
        cur.pop() |> ignore
        if last_space > 0 && last_space < cur.length() {
          // 空白の後ろで分け、残りを次の行へ
          out.push(String::from_array(cur[:last_space].to_owned()))
          let rest = cur[last_space:].to_owned()
          cur.clear()
          cur.push_iter(rest.iter())
        } else {
          out.push(String::from_array(cur))
          cur.clear()
        }
        cur.push(ch)
        last_space = -1
        // 次の行に送った文字の中の空白を探し直す
        for i, c in cur {
          if c == ' ' {
            last_space = i + 1
          }
        }
      } else if ch == ' ' {
        last_space = cur.length()
      }
    }
    out.push(String::from_array(cur))
  }
  out
}

///|
/// セルの上の端から、上揃えの 1 行めの字の上の端までの間（CSS ピクセル）。既定の 20 ピクセルの行で、上揃えと下揃えの
/// ベースラインが同じ所（上の端から 15）に来る値。
let text_top_gap = 4.0

///|
/// セルの下の端から、下揃えのいちばん下の行のベースラインまでの間（CSS ピクセル）。
let text_bottom_gap = 5.0

///|
/// n 行のうち i 番目の行のベースラインの y（収まるかは見ない）。置き方は wrap_baseline の説明のとおり。
fn line_y(
  v : @core.VAlign,
  n : Int32,
  i : Int32,
  y : Double,
  h : Double,
  font : Double,
) -> Double {
  let top = y + text_top_gap + font + i.to_double() * wrap_line_h
  let bottom = y + h - text_bottom_gap - (n - 1 - i).to_double() * wrap_line_h
  match v {
    Top => top
    Center => (top + bottom) / 2.0
    _ => bottom
  }
}

///|
/// セルの文字の n 行（折り返さないセルは 1 行）のうち i 番目（上から 0）の行のベースラインの y。セルの上の端が y、高さが h、
/// 縦の揃えが v（@view.valign_of_flags の Top、Center、Bottom）。
/// - 下揃えは、いちばん下の行のベースラインを下の端から text_bottom_gap 上に置き、上へ積む
/// - 上揃えは、1 行めの字の上の端を上の端から text_top_gap 下に置き、下へ積む
/// - 中央は、上揃えと下揃えの位置の真ん中に置く。既定の 20 ピクセルの行の 1 行は、3 つとも同じ位置になる
///
/// 字がセルに収まらない行（字の上の端がセルの上の端より上か、ベースラインが下揃えの位置より下）は None（描かない）。
/// ただし基準の行（下揃えはいちばん下、上揃えは 1 行め、中央は真ん中の行）はいつも描く（クリップで切れる）。
/// ベースラインだけで見ると、上の行の字の本体が上のセルに描かれる（クリップは格子の線の画素を切り分けない）。
/// FIXME: Excel は収まらない行を途中で切って見せる。描かないのは xcel の決め
fn wrap_baseline(
  v : @core.VAlign,
  n : Int32,
  i : Int32,
  y : Double,
  h : Double,
  font : Double,
) -> Double? {
  let ly = line_y(v, n, i, y, h, font)
  let anchor = match v {
    Top => 0
    Center => (n - 1) / 2
    _ => n - 1
  }
  if i != anchor && (ly - font < y || ly > y + h - text_bottom_gap) {
    None
  } else {
    Some(ly)
  }
}
