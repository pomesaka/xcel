///|
/// Microsoft の各関数の文書の Examples を写した表で、実装を確かめる。文書にある値なので写してよい。
/// 表は分類ごとのファイル（doc_examples_<分類>_test.mbt）に置き、check_doc_examples に渡す。

///|
/// 文書の Result の書き方。
priv enum DocWant {
  /// そのままの値（文字、真偽値、エラー値、丸めていない数）
  Exact(@core.Value)
  /// 小数 digits 桁に丸めて見せた数。差が 0.5 × 10^-digits 以下なら合う
  Rounded(Double, Int32)
}

///|
/// 文書の Examples の 1 行。cells は例の表のデータ（A1 から）、formula は `=` 付きの式。
priv struct DocExample {
  name : String
  cells : Array[(String, @core.Value)]
  formula : String
  want : DocWant
  /// TODAY と NOW が返す日のシリアル値。文書の例が「今日」を決めて結果を書いたときに合わせる。
  today : Int32
}

///|
fn doc(
  name : String,
  formula : String,
  want : DocWant,
  cells~ : Array[(String, @core.Value)] = [],
  today~ : Int32 = 46000,
) -> DocExample {
  { name, cells, formula, want, today, }
}

///|
/// 表を評価し、合わない行を「関数: 式: got …, want …」の並びで返す。
fn doc_failures(rows : Array[DocExample]) -> Array[String] {
  let out = []
  for r in rows {
    let env = env_of(r.cells, today=r.today)
    let got = ev(r.formula, env) catch {
      e => {
        out.push("\{r.name}: \{r.formula}: 読めない \{e}")
        continue
      }
    }
    let ok = match r.want {
      Exact(v) => got == v
      Rounded(x, digits) =>
        match got {
          // 余裕は許す差に比べた割合で持つ。足し算の余裕（1e-12 など）だと、1.87E-13 のような小さな値の行が何でも通る
          Number(y) =>
            (y - x).abs() <=
            0.5 * @math.pow(10.0, -digits.to_double()) * (1.0 + 1.0e-9)
          _ => false
        }
    }
    if !ok {
      out.push("\{r.name}: \{r.formula}: got \{debug_string(got)}")
    }
  }
  out
}

///|
/// 表の行がどれも合うことを確かめる。合わない行をまとめて出す。
fn check_doc_examples(rows : Array[DocExample]) -> Unit raise {
  let failures = doc_failures(rows)
  if failures.length() > 0 {
    fail(failures.join("\n"))
  }
}

///|
/// 日付の値（日のシリアル値）。
fn ymd(y : Int32, m : Int32, d : Int32) -> @core.Value {
  Number(@core.date_to_serial(y, m, d).unwrap().to_double())
}

///|
/// 日付と時刻の値。
fn ymd_hms(
  y : Int32,
  m : Int32,
  d : Int32,
  h : Int32,
  mi : Int32,
  s : Int32,
) -> @core.Value {
  Number(
    @core.date_to_serial(y, m, d).unwrap().to_double() + hms_days(h, mi, s),
  )
}

///|
/// 時刻の値（1 日に対する割合）。
fn hms(h : Int32, mi : Int32, s : Int32) -> @core.Value {
  Number(hms_days(h, mi, s))
}

///|
fn hms_days(h : Int32, mi : Int32, s : Int32) -> Double {
  (h * 3600 + mi * 60 + s).to_double() / 86400.0
}
