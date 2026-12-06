///|
/// フィルのハンドル。選んだ範囲の右下の四角をドラッグして、下、上、右、左へ写す（Excel のオートフィル）。
/// 何を書くかはこのファイルの純粋な関数が決め、ドラッグと送る処理は fill_ui.mbt が持つ。
/// 伸ばし方の根拠は Microsoft の文書（support の「Fill data automatically」「Project values in a series」
/// 「Enter a series of numbers, dates, or other items」、learn の XlAutoFillType）。未確認の振る舞いは FIXME を付けた。
/// 入れていない操作: Ctrl を押して引く、オートフィルのオプション、範囲の中へ引き戻して消す、
/// ユーザー設定リスト。ハンドルのダブルクリックは、隣の列の値の端まで下へ引いたのと同じに書く（autofill_plan）。

///|
/// 引いた向き。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum FillDir {
  Down
  Up
  Right
  Left
}

///|
fn FillDir::vertical(self : FillDir) -> Bool {
  self is (Down | Up)
}

///|
/// 元の範囲 src から (r, c) のセルまで引いたときの、向きと、引いた先の範囲（元を含まない）。
/// 動いた行と列の数の大きい軸の向きにする（Excel は 1 つの向きにしか引けない）。元の範囲の中なら None。
fn fill_target(src : Merge, r : Int32, c : Int32) -> (FillDir, Merge)? {
  let dr = if r > src.r1 {
    r - src.r1
  } else if r < src.r0 {
    r - src.r0
  } else {
    0
  }
  let dc = if c > src.c1 {
    c - src.c1
  } else if c < src.c0 {
    c - src.c0
  } else {
    0
  }
  if dr == 0 && dc == 0 {
    return None
  }
  if dr.abs() >= dc.abs() {
    if dr > 0 {
      Some((Down, { ..src, r0: src.r1 + 1, r1: r, }))
    } else {
      Some((Up, { ..src, r0: r, r1: src.r0 - 1, }))
    }
  } else if dc > 0 {
    Some((Right, { ..src, c0: src.c1 + 1, c1: c, }))
  } else {
    Some((Left, { ..src, c0: c, c1: src.c0 - 1, }))
  }
}

///|
/// 元の範囲の 1 つのセル（GET /api/range の行から読む）。date は表示の形式が日付か。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FillCell {
  entry : @view.Entry
  style : Int32
  date : Bool
}

///|
/// 1 つの並び（下か上へ引くなら 1 列、右か左へ引くなら 1 行）の伸ばし方。k は並びの頭を 0 とした位置で、
/// 下か右へ引いた先は n, n+1…、上か左へ引いた先は -1, -2…（n は元の並びの長さ）。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Series {
  /// 元の並びを繰り返して写す。式は相対参照をずらす
  Repeat
  /// 数。k の値は b + m*k
  Linear(Double, Double)
  /// 末尾が数の文字（Item1）。頭の文字、数の b と m（Linear と同じ）、数の桁（0 で埋める）
  Suffix(String, Double, Double, Int32)
  /// 並びの表（曜日、月）。表、頭の位置、1 つ進むごとの位置の差、大文字小文字
  Listed(Array[String], Int32, Int32, Case)
}

///|
#derive(Eq, Debug)
priv enum Case {
  AsList
  Upper
  Lower
}

///|
/// 確かめた英語の並び（「Enter a series…」の Monday, Tuesday… と、「Create or delete a custom list」の
/// 組み込みの曜日と月）。
let fill_lists_en : Array[Array[String]] = [
  ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
  ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],
  [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
    "Dec",
  ],
  [
    "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December",
  ],
]

///|
/// 日本語版 Excel の既定のユーザー設定リストのつもりの並び。
/// FIXME: 日本語版 Excel の既定のリストの中身（「1月」か「1 月」か、四半期の綴り、十干と十二支を持つか）を
/// Microsoft の文書でも実機でも確かめていない
let fill_lists_ja : Array[Array[String]] = [
  ["日", "月", "火", "水", "木", "金", "土"],
  [
    "日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日",
    "土曜日",
  ],
  [
    "1月", "2月", "3月", "4月", "5月", "6月", "7月", "8月", "9月", "10月",
    "11月", "12月",
  ],
  [
    "一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月",
    "九月", "十月", "十一月", "十二月",
  ],
  ["第1四半期", "第2四半期", "第3四半期", "第4四半期"],
  [
    "睦月", "如月", "弥生", "卯月", "皐月", "水無月", "文月", "葉月",
    "長月", "神無月", "霜月", "師走",
  ],
  [
    "子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌",
    "亥",
  ],
  ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"],
]

///|
/// 並びの伸ばし方を決める。
/// - 全部が数: 1 つなら写す（日付なら 1 日ずつ伸ばす）。2 つ以上なら最小二乗の直線で伸ばす（TREND と同じ値）
/// - 全部が同じ並びの表の文字: 1 つなら 1 つずつ、2 つ以上なら頭の 2 つの差で進む。差が揃わなければ写す
/// - 全部が、同じ頭の文字で末尾が数の文字: 数を、数と同じ決まりで伸ばす。1 つなら 1 ずつ
/// - ほか（式、空、真偽、型の混ざった並び）: 写す
/// FIXME: 次は Microsoft の文書で確かめていない。日付を 1 つ引くと 1 日ずつ伸びること、末尾が数の文字を 2 つ以上
/// 引いたときの伸び方、数と文字や空の混ざった並びを写すこと（Excel は数のセルだけを伸ばすかもしれない）
fn series_of(line : Array[FillCell]) -> Series {
  let n = line.length()
  if n == 0 {
    return Repeat
  }
  let nums : Array[Double] = []
  let texts : Array[String] = []
  for c in line {
    match c.entry {
      Value(Number(x)) => nums.push(x)
      Value(Text(s)) => texts.push(s)
      _ => return Repeat
    }
  }
  if nums.length() == n {
    if n == 1 {
      return if line[0].date { Linear(nums[0], 1.0) } else { Repeat }
    }
    let (b, m) = least_squares(nums)
    return Linear(b, m)
  }
  if texts.length() != n {
    return Repeat
  }
  if listed(texts) is Some(s) {
    return s
  }
  suffixed(texts).unwrap_or(Repeat)
}

///|
/// 有効数字 15 桁に丸める。0.1, 0.2 の続きを 0.30000000000000004 でなく 0.3 にする（Excel の数の精度は 15 桁）。
fn round15(x : Double) -> Double {
  if x == 0.0 || x != x || x - x != 0.0 {
    return x
  }
  let e = @math.log10(x.abs()).floor()
  let scale = @math.pow(10.0, 14.0 - e)
  if scale == 0.0 || scale - scale != 0.0 {
    return x
  }
  (x * scale).round() / scale
}

///|
/// 位置 0, 1, …, n-1 の値 ys に合う直線の（切片, 傾き）。
fn least_squares(ys : Array[Double]) -> (Double, Double) {
  let n = ys.length().to_double()
  let mx = (n - 1.0) / 2.0
  let my = ys.fold(init=0.0, (s, y) => s + y) / n
  let mut sxy = 0.0
  let mut sxx = 0.0
  for i, y in ys {
    let dx = i.to_double() - mx
    sxy = sxy + dx * (y - my)
    sxx = sxx + dx * dx
  }
  let m = sxy / sxx
  (my - m * mx, m)
}

///|
fn listed(texts : Array[String]) -> Series? {
  for list in fill_lists_en.iter().concat(fill_lists_ja.iter()) {
    let idx : Array[Int32] = []
    for t in texts {
      let low = t.to_lower()
      match list.search_by(x => x.to_lower() == low) {
        Some(i) => idx.push(i)
        None => break
      }
    }
    if idx.length() != texts.length() {
      continue
    }
    let len = list.length()
    let step = if idx.length() == 1 { 1 } else { idx[1] - idx[0] }
    let ok = idx
      .iter()
      .mapi((i, x) => (x - idx[0] - i * step) % len == 0)
      .all(b => b)
    if !ok {
      return None
    }
    let first = texts[0]
    let case_ = if first != first.to_lower() && first == first.to_upper() {
      Upper
    } else if first != first.to_upper() && first == first.to_lower() {
      Lower
    } else {
      AsList
    }
    return Some(Listed(list, idx[0], step, case_))
  }
  None
}

///|
/// 末尾の数字の前で分ける。末尾が数字でなければ None。
fn split_suffix(s : String) -> (String, String)? {
  let cs = s.to_array()
  let mut i = cs.length()
  while i > 0 && cs[i - 1] >= '0' && cs[i - 1] <= '9' {
    i = i - 1
  }
  if i == cs.length() {
    return None
  }
  Some((String::from_array(cs[:i]), String::from_array(cs[i:])))
}

///|
fn suffixed(texts : Array[String]) -> Series? {
  let parts = texts.map(split_suffix)
  guard parts[0] is Some((head, digits)) else { return None }
  // 15 桁を超える番号は Double で持つと桁が崩れるので、伸ばさずに写す
  if parts.iter().any(p => p is Some((_, d)) && d.length() > 15) {
    return None
  }
  let nums : Array[Double] = []
  for p in parts {
    guard p is Some((h, d)) && h == head else { return None }
    nums.push(
      d
      .iter()
      .fold(init=0.0, (x, ch) => {
        x * 10.0 + (ch.to_int() - '0'.to_int()).to_double()
      }),
    )
  }
  let (b, m) = if nums.length() == 1 {
    (nums[0], 1.0)
  } else {
    least_squares(nums)
  }
  Some(Suffix(head, b, m, digits.length()))
}

///|
/// 位置 k の中身。src は繰り返すときに写す元のセル、from はその位置、at は書く位置。
/// 読めない式はずらせないので Err（ずらさずに写すと、別のセルを指す式が正しそうに書かれる）。
fn Series::entry_at(
  self : Series,
  k : Int32,
  src : FillCell,
  from : @core.CellRef,
  at : @core.CellRef,
) -> Result[@view.Entry, String] {
  let kd = k.to_double()
  let v : @view.Entry = match self {
    Repeat =>
      match src.entry {
        Formula(f) =>
          match
            (Some(@formula.shift_formula(f, from, at)) catch { _ => None }) {
            Some(g) => Formula(g)
            None =>
              return Err(
                "フィルできない。\{from.to_a1()} の式を読めないので、ずらせない",
              )
          }
        v => v
      }
    Linear(b, m) => Value(Number(round15(b + m * kd)))
    Suffix(head, b, m, width) => {
      // 数の向きを逆に越えても、符号は付けない（文字の一部としての数のため）
      // FIXME: Item1 を上へ引いたときの Item0 より先を Excel が何にするかを確かめていない
      let x = (b + m * kd).round().abs()
      let digits = x.to_int64().to_string()
      let pad = "0".repeat(@cmp.maximum(0, width - digits.length()))
      Value(Text(head + pad + digits))
    }
    Listed(list, start, step, case_) => {
      let len = list.length()
      let i = ((start + step * k) % len + len) % len
      let s = list[i]
      Value(
        Text(
          match case_ {
            AsList => s
            Upper => s.to_upper()
            Lower => s.to_lower()
          },
        ),
      )
    }
  }
  Ok(v)
}

///|
/// 元の範囲 src（cells はその中身。行ごと）を、向き dir に引いた先の範囲 target へ伸ばす書き込み。
/// 並びごとに伸ばし方を決める。書式は、繰り返したときに写す元のセルの書式を写す（Excel の既定は値と書式を写す）。
/// FIXME: 複数の列（行）を引いたとき、Excel が列（行）ごとに別に伸ばすかを確かめていない
fn fill_writes(
  cells : Array[Array[FillCell]],
  src : Merge,
  dir : FillDir,
  target : Merge,
) -> Result[Array[@view.CellWrite], String] {
  let vertical = dir.vertical()
  let forward = dir is (Down | Right)
  let lines = if vertical { src.c1 - src.c0 + 1 } else { src.r1 - src.r0 + 1 }
  let n = if vertical { src.r1 - src.r0 + 1 } else { src.c1 - src.c0 + 1 }
  let reach = if vertical {
    target.r1 - target.r0 + 1
  } else {
    target.c1 - target.c0 + 1
  }
  let out : Array[@view.CellWrite] = []
  for j in 0..<lines {
    let line = Array::makei(n, i => {
      if vertical {
        cells[i][j]
      } else {
        cells[j][i]
      }
    })
    let series = series_of(line)
    for t in 0..<reach {
      let k = if forward { n + t } else { -1 - t }
      let i = (k % n + n) % n
      let place = fn(p : Int32) -> @core.CellRef {
        if vertical {
          { row: src.r0 + p, col: src.c0 + j, }
        } else {
          { row: src.r0 + j, col: src.c0 + p, }
        }
      }
      let at : @core.CellRef = place(k)
      let from : @core.CellRef = place(i)
      let entry = match series.entry_at(k, line[i], from, at) {
        Ok(e) => e
        Err(why) => return Err(why)
      }
      out.push({ at, entry, expect: None, style: Some(Set(line[i].style)), })
    }
  }
  // 上から、左から順にする（書き込みの返事と元に戻すが読みやすいように）
  out.sort_by((a, b) => {
    let r = a.at.row.compare(b.at.row)
    if r != 0 {
      r
    } else {
      a.at.col.compare(b.at.col)
    }
  })
  Ok(out)
}

///|
/// フィルのハンドルのダブルクリックで、どこまで下へ埋めるか（Excel の動き）。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum AutofillPlan {
  /// 隣の列のすぐ下に値が無いので、何もしない
  Nothing
  /// 下の 1 行だけ埋める（隣の列の値が 1 行で切れる）
  OneRow
  /// 列 c の、元の範囲のすぐ下の行から値の続く端まで（端はサーバーの GET /api/edge に聞く）
  ToEdgeOf(Int32)
  /// 隣の列のセルを読み込んでいないので決められない
  NotLoaded
}

///|
/// 元の範囲 src の左の列、無ければ右の列の、すぐ下の 2 行に値があるかで、埋める先を決める。
/// has_value(r, c) はセルに値があるか（読み込んでいなければ None）。cols はシートの列の数。
/// FIXME: Microsoft の文書で未確認（Fill data automatically などは引くことしか書かない）。左を先に見ること、
/// 埋める列の下に値があっても上書きすることは、実機でも確かめていない
fn autofill_plan(
  src : Merge,
  cols : Int32,
  has_value : (Int32, Int32) -> Bool?,
) -> AutofillPlan {
  let next = src.r1 + 1
  let sides = [src.c0 - 1, src.c1 + 1].filter(c => c >= 0 && c < cols)
  for c in sides {
    match has_value(next, c) {
      None => return NotLoaded
      Some(false) => continue
      Some(true) =>
        return match has_value(next + 1, c) {
          None => NotLoaded
          Some(false) => OneRow
          Some(true) => ToEdgeOf(c)
        }
    }
  }
  Nothing
}
