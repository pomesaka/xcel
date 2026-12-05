///|
/// 試しの評価器。eval は数の綴りを数に、"x" を文字に、X を評価できないとし、
/// IS1 は評価するセルが基準から 1 列右なら真にする。expand は LIST を固定の値の並びにする。
let vev : @core.ValidationEvaluator = {
  eval: fn(f, origin, at) {
    match f {
      "X" => Err("未実装の関数")
      "NA" => Ok(Error(NA))
      "IS1" => Ok(Bool(at.col - origin.col == 1))
      _ =>
        if f.has_prefix("\"") {
          Ok(Text(f[1:f.length() - 1].to_owned()))
        } else {
          Ok(Number(@string.parse_double(f) catch { _ => 0.0 }))
        }
    }
  },
  expand: fn(f, _) {
    match f {
      "LIST" => Ok([Text("高"), Empty, Text("Mid"), Number(3.0)])
      _ => Err("範囲を読めない " + f)
    }
  },
}

///|
fn dv(
  kind : @core.ValidationKind,
  allow_blank~ : Bool = true,
) -> @core.DataValidation {
  {
    ranges: [rng("B2:C9")],
    kind,
    allow_blank,
    show_dropdown: true,
    error_style: Stop,
    show_prompt: false,
    show_error: true,
    prompt: None,
    error: None,
  }
}

///|
test "選択肢の並びを読む" {
  let cases : Array[(String, Array[String]?)] = [
    ("\"A,B,C\"", Some(["A", "B", "C"])),
    ("\"A, B\"", Some(["A", " B"])),
    ("\"say \"\"hi\"\",x\"", Some(["say \"hi\"", "x"])),
    ("\"\"", Some([""])),
    ("Sheet2!$A$1:$A$9", None),
    ("\"A", None),
  ]
  for case in cases {
    let (f, want) = case
    assert_eq((f, @core.parse_list_literal(f)), (f, want))
  }
}

///|
test "選択肢を展開する" {
  let cases : Array[(@core.ValidationKind, Result[Array[@core.Value], String]?)] = [
    (List("\"a,b\""), Some(Ok([Text("a"), Text("b")]))),
    (List("LIST"), Some(Ok([Text("高"), Text("Mid"), Number(3.0)]))), // 空は入れない
    (List("BAD"), Some(Err("範囲を読めない BAD"))),
    (Custom("TRUE"), None),
  ]
  for case in cases {
    let (kind, want) = case
    assert_eq(dv(kind).choices(vev), want)
  }
}

///|
test "値が入力規則に合うか" {
  let at = cref("B2")
  let cases : Array[(@core.ValidationKind, @core.Value, Result[Bool, String])] = [
    (AnyValue, Text("x"), Ok(true)),
    (List("\"a,b\""), Text("A"), Ok(true)), // 大文字小文字を区別しない
    (List("\"a,b\""), Text("c"), Ok(false)),
    (List("\"1,2\""), Number(1.0), Ok(true)), // 選択肢の文字と数を文字で比べる
    (List("LIST"), Text("mid"), Ok(true)),
    (List("LIST"), Number(3.0), Ok(true)),
    (List("BAD"), Text("x"), Err("範囲を読めない BAD")),
    (Whole(Between("1", "10")), Number(5.0), Ok(true)),
    (Whole(Between("1", "10")), Number(5.5), Ok(false)),
    (Whole(Between("1", "10")), Text("5"), Ok(false)),
    (Decimal(GreaterThan("0")), Number(0.5), Ok(true)),
    (Decimal(GreaterThan("0")), Number(0.0), Ok(false)),
    (Decimal(GreaterThan("X")), Number(1.0), Err("未実装の関数")),
    (Decimal(Equal("NA")), Number(1.0), Ok(false)),
    (Date(GreaterThanOrEqual("45292")), Number(45292.0), Ok(true)),
    (Time(LessThan("0.5")), Number(0.75), Ok(false)),
    (TextLength(LessThanOrEqual("3")), Text("abc"), Ok(true)),
    (TextLength(LessThanOrEqual("3")), Text("abcd"), Ok(false)),
    (TextLength(Equal("4")), Number(1234.0), Ok(true)), // 数は表示の文字の長さ
    (Custom("IS1"), Text("x"), Ok(false)), // B2 は基準 B2 から 0 列
    (Custom("X"), Text("x"), Err("未実装の関数")),
  ]
  for case in cases {
    let (kind, v, want) = case
    assert_eq((kind, v, dv(kind).accepts(v, at, vev)), (kind, v, want))
  }
  // 相対参照は、評価するセルの分だけずれる。
  assert_eq(dv(Custom("IS1")).accepts(Text("x"), cref("C2"), vev), Ok(true))
}

///|
test "空の値は allow_blank のとおり" {
  let cases = [(true, true), (false, false)]
  for case in cases {
    let (allow, want) = case
    let v = dv(Whole(Equal("1")), allow_blank=allow)
    assert_eq(v.accepts(Empty, cref("B2"), vev), Ok(want))
  }
}

///|
test "セルに掛かる入力規則" {
  let s = @core.Sheet::new("S")
  s.add_validation(dv(AnyValue)).unwrap()
  let cases : Array[(String, Bool)] = [
    ("B2", true),
    ("C9", true),
    ("A1", false),
    ("D2", false),
  ]
  for case in cases {
    let (a1, want) = case
    assert_eq((a1, s.validation_at(cref(a1)) is Some(_)), (a1, want))
  }
}

///|
/// 能力の確かめのブックの入力規則と同じ形（sqref の 2 つ目の範囲が上にあり、式はその左上を基準に書かれる）。
test "規則の式の基準は、sqref に書いた順でなく、範囲の並びの左上" {
  let cases : Array[(Array[String], String)] = [
    (["B2:C9"], "B2"),
    (["R6:S6", "O5:P556"], "O5"),
    (["C3:D4", "F1"], "F1"),
    (["D5", "B5:B9"], "B5"),
  ]
  for c in cases {
    let v = { ..dv(Custom("IS1")), ranges: c.0.map(rng), }
    assert_eq(v.origin().to_a1(), c.1, msg=c.0.join(" "))
  }
}
