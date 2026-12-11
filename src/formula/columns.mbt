///|
/// 表の列の名前の変更と列の削除で、構造化参照の綴りを書き換える。

///|
/// 式の場所から見た、名前を省いた構造化参照（`[a]`、`[@a]`）の指す先。
priv enum ColumnScope {
  /// 列の表を指す（式のセルがその表の中にある）
  Inside
  /// ほかの表を指すか、どの表も指さない
  Outside
  /// 場所で決められない
  Unplaced
}

///|
/// table の表の列 from を名指す構造化参照を書き換える。to が Some なら列の名前をその名前に、None（列を消す）なら断る。
/// 名指すのは、列の範囲の両端（`T[[a]:[c]]` の a と c）。間の列は名指していない（Expr::structured_refs と同じ）。
/// 表の名前と列の名前は大文字と小文字を区別しない。断るなら None。
fn Expr::rename_column(
  self : Expr,
  table : String,
  from : String,
  to : String?,
  scope : ColumnScope,
) -> Expr? {
  let lower_table = @core.name_key(table)
  let lower_from = @core.name_key(from)
  let mut refused = false
  // 構造化参照が列の表を指すか。Unplaced で名前を省いた参照は、決められないので None
  let ours = (r : StructuredRef) => {
    match (r.table, scope) {
      (Some(t), _) => Some(@core.name_key(t) == lower_table)
      (None, Inside) => Some(true)
      (None, Outside) => Some(false)
      (None, Unplaced) => None
    }
  }
  fn go(e : Expr) -> Expr {
    match e {
      Structured({ cols: Some((a, b)), .. } as r) => {
        let hit_a = @core.name_key(a) == lower_from
        let hit_b = @core.name_key(b) == lower_from
        guard hit_a || hit_b else { return e }
        match (ours(r), to) {
          (Some(false), _) => e
          (Some(true), Some(t)) =>
            Structured({
              ..r,
              cols: Some((if hit_a { t } else { a }, if hit_b { t } else { b })),
            })
          (Some(true), None) | (None, _) => {
            refused = true
            e
          }
        }
      }
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Apply(f, args) => Apply(go(f), args.map(go))
      Paren(x) => Paren(go(x))
      Union(xs) => Union(xs.map(go))
      Structured(_)
      | Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Cell(_)
      | Area(_)
      | Ref3d(_)
      | Name(_)
      | SheetName(_, _)
      | External(_, _)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing => e
    }
  }
  let out = go(self)
  if refused {
    None
  } else {
    Some(out)
  }
}

///|
/// 表の列の名前の変更（to が Some）か列の削除（to が None）で式を書き換える関数の組
/// （@core.CellWriter::rename_table_column と、列を消す編集の確かめに渡す）。
/// 指す先の変わらない式は元の綴りのまま返す（sheet_rewrite と同じ）。読めない式と、列の削除で消える列を名指す式は None。
/// 列の名前の変更は参照をずらさないので、drow と dcol は使わない。
/// read は綴りを読む関数（line_edit_rewrite と同じ）。
pub fn column_rewrite(
  table : String,
  from : String,
  to : String?,
  read~ : (String) -> Expr? = read_or_none,
) -> @core.ColumnRewrite {
  let make = (scope : ColumnScope) => {
    fn(text : String, _home : String, _drow : Int32, _dcol : Int32) -> String? {
      guard read_rewritable(text, read) is Some(nf) else { return None }
      let items = []
      for e in nf.items {
        guard e.rename_column(table, from, to, scope) is Some(x) else {
          return None
        }
        items.push(x)
      }
      let out = { items, }
      if out == nf {
        Some(text)
      } else {
        Some(out.to_formula())
      }
    }
  }
  { inside: make(Inside), outside: make(Outside), unplaced: make(Unplaced), }
}
