///|
/// Google スプレッドシートの書き出しが、Excel に無い関数の式を包んだ式から導く、元の式。
/// 書き出しは `IFERROR(__xludf.DUMMYFUNCTION("元の式"), 値)` と書き、配列の結果の左上でないセルは
/// 元の式の代わりに `"COMPUTED_VALUE"` を入れる。
#derive(Eq, Debug)
pub(all) enum GoogleOriginal {
  /// 元の式。先頭の `=` は付けない（read の formula と同じ）
  Formula(String)
  /// 配列の結果の一部（元の式は、配列の左上のセルにある）
  ArrayPart
}

///|
/// 式の文字が Google の書き出しの包みなら、元の式。違えば None。式の文字は、xlsx の綴りでも画面の綴りでもよい。
pub fn google_original(formula : String) -> GoogleOriginal? {
  let e = @formula.parse(formula) catch { _ => return None }
  guard e is Call("IFERROR", [Call("DUMMYFUNCTION", [Text(src)]), _]) else {
    return None
  }
  if src == "\"COMPUTED_VALUE\"" {
    Some(ArrayPart)
  } else if src.strip_prefix("=") is Some(rest) {
    Some(Formula(rest.to_owned()))
  } else {
    Some(Formula(src))
  }
}

///|
/// read と /api/cell の google の欄。`{"formula": 元の式}` か `{"array_part": true}`。
pub fn GoogleOriginal::to_json(self : GoogleOriginal) -> Json {
  match self {
    Formula(f) => { "formula": Json::string(f) }
    ArrayPart => { "array_part": true }
  }
}

///|
/// GoogleOriginal::to_json の形から。読めなければ None。
pub fn GoogleOriginal::of_json(j : Json) -> GoogleOriginal? {
  match j {
    Object(o) =>
      match (o.get("formula"), o.get("array_part")) {
        (Some(String(f)), _) => Some(Formula(f))
        (_, Some(True)) => Some(ArrayPart)
        _ => None
      }
    _ => None
  }
}
