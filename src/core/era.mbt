///|
/// 日本の元号。表示の形式の `g`、`gg`、`ggg` が名前を、`e`、`ee` が元号の年を出す。
/// 境の日の出典は era_table に書く。
priv struct Era {
  /// 元号が始まった日。この日から新しい元号の 1 年。
  start : Date
  /// `g` の 1 文字、`gg` の 1 字、`ggg` の名前。
  letter : String
  short : String
  name : String
}

///|
/// 新しい順。境の日は Windows の元号の表（https://learn.microsoft.com/en-us/windows/win32/intl/era-handling-for-the-japanese-calendar
/// の明治〜平成）と KB4469068（令和の 2019-05-01）。明治の始まりは改元の 1868-10-23 でなく、Windows の表と同じ 1868-01-01。
/// Excel の日付は 1900 年から（1904 年基準でも 1904 年から）なので、明治より前は要らない。
let era_table : Array[Era] = [
  {
    start: { year: 2019, month: 5, day: 1, },
    letter: "R",
    short: "令",
    name: "令和",
  },
  {
    start: { year: 1989, month: 1, day: 8, },
    letter: "H",
    short: "平",
    name: "平成",
  },
  {
    start: { year: 1926, month: 12, day: 25, },
    letter: "S",
    short: "昭",
    name: "昭和",
  },
  {
    start: { year: 1912, month: 7, day: 30, },
    letter: "T",
    short: "大",
    name: "大正",
  },
  {
    start: { year: 1868, month: 1, day: 1, },
    letter: "M",
    short: "明",
    name: "明治",
  },
]

///|
fn date_key(d : Date) -> Int32 {
  d.year * 10000 + d.month * 100 + d.day
}

///|
/// 日付の元号と、元号の年（元年は 1）。明治より前は None。
fn japanese_era(d : Date) -> (Era, Int32)? {
  for era in era_table {
    if date_key(d) >= date_key(era.start) {
      return Some((era, d.year - era.start.year + 1))
    }
  }
  None
}

///|
/// `aaa` の日本語の曜日。日曜から。
let ja_weekdays : Array[String] = [
  "日", "月", "火", "水", "木", "金", "土",
]
