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
  let ly = y + h - 5.0 - (n - 1 - i).to_double() * wrap_line_h
  // いちばん下の行は、低い行でも折り返さないセルと同じく描く（クリップで切れる）
  if i < n - 1 && ly - font < y {
    None
  } else {
    Some(ly)
  }
}
