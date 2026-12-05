///|
/// xlsx の色。スタイルの塗りと文字の色、表示の形式の [Red] などが使う。
/// 書かれた指定をそのまま持ち、#RRGGBB には Color::to_hex でテーマの色の表を渡して直す。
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

///|
/// 色を #RRGGBB にするのに要る、ブックごとの表。
pub(all) struct ColorContext {
  /// テーマの色。theme1.xml の clrScheme に書かれた順（dk1、lt1、dk2、lt2、accent1〜6、hlink、folHlink）の RGB。
  /// セルの `theme="n"` との番号の対応（0 と 1、2 と 3 の入れ替え）は Color::to_hex が受け持つ。
  theme : Array[UInt32]
  /// styles.xml の indexedColors で置き換えたパレット。None なら既定の 64 色。
  indexed : Array[UInt32]?
}

///|
/// Excel の既定のパレット（indexed の 0〜63）。64 はシステムの前景色、65 は背景色。
let default_palette : Array[UInt32] = [
  0x000000, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0xFF00FF, 0x00FFFF,
  0x000000, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0xFF00FF, 0x00FFFF,
  0x800000, 0x008000, 0x000080, 0x808000, 0x800080, 0x008080, 0xC0C0C0, 0x808080,
  0x9999FF, 0x993366, 0xFFFFCC, 0xCCFFFF, 0x660066, 0xFF8080, 0x0066CC, 0xCCCCFF,
  0x000080, 0xFF00FF, 0xFFFF00, 0x00FFFF, 0x800080, 0x800000, 0x008080, 0x0000FF,
  0x00CCFF, 0xCCFFFF, 0xCCFFCC, 0xFFFF99, 0x99CCFF, 0xFF99CC, 0xCC99FF, 0xFFCC99,
  0x3366FF, 0x33CCCC, 0x99CC00, 0xFFCC00, 0xFF9900, 0xFF6600, 0x666699, 0x969696,
  0x003366, 0x339966, 0x003300, 0x333300, 0x993300, 0x993366, 0x333399, 0x333333,
]

///|
/// 色を #RRGGBB にする。Auto、表に無い番号は None（呼ぶ側が文字なら黒、塗りなら無しとして扱う）。
/// Rgb の上位 8 ビット（アルファ）は捨てる。Excel もセルの色では使わない。
pub fn Color::to_hex(self : Color, ctx : ColorContext) -> String? {
  let rgb : UInt32? = match self {
    Auto => None
    Rgb(argb) => Some(argb & 0xFFFFFF)
    Indexed(n) =>
      match n {
        64 => Some(0x000000)
        65 => Some(0xFFFFFF)
        _ => {
          let pal = match ctx.indexed {
            Some(p) => p
            None => default_palette
          }
          match pal.get(n) {
            Some(c) => Some(c & 0xFFFFFF)
            None => None
          }
        }
      }
    Theme(n, tint) => {
      // セルの theme の 0〜3 は lt1、dk1、lt2、dk2 を指し、clrScheme の順（dk1、lt1、dk2、lt2）と入れ替わる。
      let k = match n {
        0 => 1
        1 => 0
        2 => 3
        3 => 2
        _ => n
      }
      match ctx.theme.get(k) {
        Some(c) => Some(apply_tint(c & 0xFFFFFF, tint))
        None => None
      }
    }
  }
  match rgb {
    Some(c) => Some(hex6(c))
    None => None
  }
}

///|
/// `#RRGGBB`。色の数の下 24 ビット。
pub fn rgb_hex(c : UInt32) -> String {
  hex6(c)
}

///|
/// `AARRGGBB`（xlsx の `rgb` の属性の形）。
pub fn argb_hex(c : UInt32) -> String {
  let digits = "0123456789ABCDEF"
  let buf = StringBuilder()
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    let d = ((c >> shift) & 0xF).reinterpret_as_int()
    buf.write_char(digits.get_char(d).unwrap())
  }
  buf.to_string()
}

///|
/// `AARRGGBB` か `RRGGBB`（大文字小文字を問わない）を数にする。6 桁ならアルファを FF とする。ほかの形は None。
pub fn parse_argb_hex(s : StringView) -> UInt32? {
  guard s.length() == 8 || s.length() == 6 else { return None }
  let mut v : UInt32 = 0
  for ch in s {
    let d = match ch {
      '0'..<='9' => ch.to_int() - '0'.to_int()
      'a'..<='f' => ch.to_int() - 'a'.to_int() + 10
      'A'..<='F' => ch.to_int() - 'A'.to_int() + 10
      _ => return None
    }
    v = v * 16 + d.reinterpret_as_uint()
  }
  if s.length() == 6 {
    v = v | 0xFF000000
  }
  Some(v)
}

///|
fn hex6(c : UInt32) -> String {
  let digits = "0123456789ABCDEF"
  let buf = StringBuilder()
  buf.write_char('#')
  for shift in [20, 16, 12, 8, 4, 0] {
    let d = ((c >> shift) & 0xF).reinterpret_as_int()
    buf.write_char(digits.get_char(d).unwrap())
  }
  buf.to_string()
}

///|
/// tint を HSL の明るさに当てる（ECMA-376 18.8.19 の式）。負なら暗く L * (1 + tint)、
/// 正なら明るく L * (1 - tint) + tint。
/// Excel の画面のテーマの色の一覧とは、チャンネルごとに 1 ずれることがある（#4472C4 の 40% 明るくが
/// Excel では #8EA9DB、ここでは #8FAADC）。Windows の HLS の整数の目盛り（0〜240）でも全部は合わず、
/// Excel の計算の仕方は未検証。
fn apply_tint(rgb : UInt32, tint : Double) -> UInt32 {
  if tint == 0.0 {
    return rgb
  }
  let r = ((rgb >> 16) & 0xFF).to_double() / 255.0
  let g = ((rgb >> 8) & 0xFF).to_double() / 255.0
  let b = (rgb & 0xFF).to_double() / 255.0
  let max = @cmp.maximum(r, @cmp.maximum(g, b))
  let min = @cmp.minimum(r, @cmp.minimum(g, b))
  let l = (max + min) / 2.0
  let d = max - min
  let (h, s) = if d == 0.0 {
    (0.0, 0.0)
  } else {
    let s = if l > 0.5 { d / (2.0 - max - min) } else { d / (max + min) }
    let h = if max == r {
      (g - b) / d + (if g < b { 6.0 } else { 0.0 })
    } else if max == g {
      (b - r) / d + 2.0
    } else {
      (r - g) / d + 4.0
    }
    (h / 6.0, s)
  }
  let l2 = if tint < 0.0 { l * (1.0 + tint) } else { l * (1.0 - tint) + tint }
  let (r2, g2, b2) = if s == 0.0 {
    (l2, l2, l2)
  } else {
    let q = if l2 < 0.5 { l2 * (1.0 + s) } else { l2 + s - l2 * s }
    let p = 2.0 * l2 - q
    (
      hue_to_rgb(p, q, h + 1.0 / 3.0),
      hue_to_rgb(p, q, h),
      hue_to_rgb(p, q, h - 1.0 / 3.0),
    )
  }
  let to8 = fn(x : Double) -> UInt32 {
    let v = (x * 255.0).round()
    let v = if v < 0.0 { 0.0 } else if v > 255.0 { 255.0 } else { v }
    v.to_int().reinterpret_as_uint()
  }
  (to8(r2) << 16) | (to8(g2) << 8) | to8(b2)
}

///|
fn hue_to_rgb(p : Double, q : Double, t0 : Double) -> Double {
  let t = if t0 < 0.0 { t0 + 1.0 } else if t0 > 1.0 { t0 - 1.0 } else { t0 }
  if t < 1.0 / 6.0 {
    p + (q - p) * 6.0 * t
  } else if t < 1.0 / 2.0 {
    q
  } else if t < 2.0 / 3.0 {
    p + (q - p) * (2.0 / 3.0 - t) * 6.0
  } else {
    p
  }
}
