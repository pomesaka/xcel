///|
/// 折り返すセル（xf の wrapText、塊の FLAG_WRAP）の文字を、描く行に分ける決まり。DOM に触れない。

///|
/// 折り返した n 行のうち i 番目（上から 0）の行のベースラインの y。セルの上の端が y、高さが h。
/// 下の行から上へ積み（下揃え）、字の上の端（ベースラインから font 上）がセルの上の端より上に出る行は None（描かない）。いちばん下の行はいつも描く。
/// ベースラインだけで見ると、上の行の字の本体が上のセルに描かれる（クリップは格子の線の画素を切り分けない）。
/// FIXME: Excel は収まらない上の行を途中で切って見せる。描かないのは xcel の決め
fn wrap_baseline(
  n : Int32,
  i : Int32,
  y : Double,
  h : Double,
  font : Double,
) -> Double? {
  let ly = y + h - 5.0 - (n - 1 - i).to_double() * @view.wrap_line_h
  // いちばん下の行は、低い行でも折り返さないセルと同じく描く（クリップで切れる）
  if i < n - 1 && ly - font < y {
    None
  } else {
    Some(ly)
  }
}
