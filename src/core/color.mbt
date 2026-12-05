///|
/// xlsx の色。スタイルの塗りと文字の色、表示の形式の [Red] などが使う。
/// 色の値に直すのはテーマの部品を読む側（画面）の仕事で、ここでは書かれた指定をそのまま持つ。
#derive(Eq, Debug)
pub(all) enum Color {
  /// `auto="1"`。文字なら黒、枠なら既定の色。
  Auto
  /// `rgb="FFRRGGBB"` の ARGB。
  Rgb(UInt32)
  /// `indexed="n"`。既定の 64 色のパレットの番号。
  Indexed(Int32)
  /// `theme="n" tint="t"`。テーマの色の番号と明るさの補正（-1.0〜1.0）。
  Theme(Int32, Double)
}
