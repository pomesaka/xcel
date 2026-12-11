///|
/// 定義された名前の綴りが before から変わった名前を、（ほかの名前を通しても）読む式のセル。
/// 行の編集やシートの削除で名前の中の参照が書き換わっても、名前を使う式の綴りは変わらず、作り直した依存は
/// 書き換えた後の参照しか見ないので、消えたセルを読んでいた式を計算し直す種にならない。ここで拾って計算し直す。
/// 名前は大文字小文字を区別せず、シートだけの名前も同じ名前として広めに拾う（多めに計算し直すだけで値は変わらない）。
/// 名前で呼ぶ関数（名前の管理に置いた LAMBDA）も、名前を使うと見る。
fn Calc::name_readers(
  self : Calc,
  before : Array[@core.DefinedName],
) -> Array[CellKey] {
  let old : Map[String, Array[String]] = Map([])
  for d in before {
    let k = @core.name_key(d.name)
    match old.get(k) {
      Some(a) => a.push(d.formula)
      None => old[k] = [d.formula]
    }
  }
  let names = self.book.defined_names()
  let affected : Set[String] = Set([])
  for d in names {
    let k = @core.name_key(d.name)
    if old.get(k) is Some(a) && !a.contains(d.formula) {
      affected.insert(k)
    }
  }
  // 変わった名前を読む名前も、変わった名前とみなす
  let mut grew = !affected.is_empty()
  while grew {
    grew = false
    for d in names {
      let k = @core.name_key(d.name)
      if !affected.contains(k) &&
        self.parse_name(d.formula) is Some(e) &&
        names_used(e).iter().any(x => affected.contains(x)) {
        affected.insert(k)
        grew = true
      }
    }
  }
  if affected.is_empty() {
    return []
  }
  let out = []
  for key, f in self.formulas {
    if names_used(expr_of(key, f)).iter().any(x => affected.contains(x)) {
      out.push(key)
    }
  }
  out
}

///|
/// 式が使う名前（値として使う名前と、名前で呼ぶ関数）を小文字で。Calc::walk_names と同じ組で名前をたどる。
fn names_used(e : @formula.Expr) -> Array[String] {
  [
    ..e.defined_names(),
    ..e.sheet_names().map(q => q.1),
    ..e.unimplemented_functions(),
  ].map(x => @core.name_key(x))
}

///|
/// シートの並びの位置を読む関数（SHEET、SHEETS）を、式か使う名前の中に含む式のセル。シートの並べ替えの前に呼ぶ。
pub fn Calc::sheet_order_readers(self : Calc) -> Array[CellKey] {
  let out = []
  for key, f in self.formulas {
    if f.reads_sheet_order {
      out.push(key)
    }
  }
  out.sort()
  out
}

///|
/// sheet のシートのセルを読む式のセル（3D 参照で並びの間に入るものも、評価で決まる参照で読むものも）。
/// シートの削除の前の Calc で呼ぶ。消すシートを並びの間に持つ 3D 参照は綴りが変わらず、作り直した依存は消した後の
/// 並びしか見ないので、ここで拾って計算し直す。シートの名前は大文字小文字を区別しない。順は CellKey の比べ方の順。
pub fn Calc::sheet_readers(self : Calc, sheet : String) -> Array[CellKey] {
  guard self.canonical(sheet) is Some(name) else { return [] }
  let out = []
  for key, f in self.formulas {
    let dynamic = match f.dynamic {
      Evaluated(rs) => rs
      NoDynamic | Unevaluated => []
    }
    if f.precedents.iter().any(p => p.0 == name) ||
      dynamic.iter().any(p => p.0 == name) {
      out.push(key)
    }
  }
  out.sort()
  out
}
