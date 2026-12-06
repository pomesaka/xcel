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
}

///|
fn doc(
  name : String,
  formula : String,
  want : DocWant,
  cells~ : Array[(String, @core.Value)] = [],
) -> DocExample {
  { name, cells, formula, want, }
}

///|
/// 表を評価し、合わない行を「関数: 式: got …, want …」の並びで返す。
fn doc_failures(rows : Array[DocExample]) -> Array[String] {
  let out = []
  for r in rows {
    let env = env_of(r.cells)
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
          Number(y) =>
            (y - x).abs() <=
            0.5 * @math.pow(10.0, -digits.to_double()) + 1.0e-12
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
