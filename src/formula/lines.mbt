///|
/// 行か列の挿入と削除で、式の参照をずらす。edited のシートを指す参照だけを、相対か絶対かに依らず、
/// 編集の軸に沿って移る先へ動かす（@core.LineEdit の決まり）。シート名の無い参照は、式のある home のシートを指す。
/// 単独のセルの参照が消えたら #REF!、範囲は残った部分に縮み、全部が消えたら #REF! にする。
/// 軸に沿わない全体の参照（行の編集の `A:A`、列の編集の `1:1`）は変えない。
/// 帯の編集（セルの挿入と削除）では、帯の中の単独のセルと、直交の幅が全部帯の中の範囲だけを動かす（@core.LineEdit::range）。
/// 行全体か列全体の参照は、帯がシートの幅を全部覆うときだけ動かす。
pub fn Expr::edit_lines(
  self : Expr,
  edit : @core.LineEdit,
  home~ : String,
  edited~ : String,
) -> Expr {
  let target = edited.to_lower()
  let hits = (sheet : String?) => {
    match sheet {
      Some(s) => s.to_lower() == target
      None => home.to_lower() == target
    }
  }
  let by_rows = edit.axis() is @core.Axis::Rows
  // 軸の座標を CellAddr から読み、書く
  let pos = (a : CellAddr) => if by_rows { a.row } else { a.col }
  let pos_of = (c : @core.CellRef) => if by_rows { c.row } else { c.col }
  let put = (a : CellAddr, i : Int32) => {
    if by_rows {
      { ..a, row: i, }
    } else {
      { ..a, col: i, }
    }
  }
  // 列だけか行だけの範囲の端（`A:C` か `1:3`）。軸に沿うものだけをずらす
  let line_area = (
    sheet : String?,
    a : LineRef,
    b : LineRef,
    make : (LineRef, LineRef) -> AreaRef,
  ) => {
    let (lo, hi) = if a.index <= b.index {
      (a.index, b.index)
    } else {
      (b.index, a.index)
    }
    // 行全体（`3:5`）か列全体（`B:D`）の範囲。帯がその直交の幅を全部覆わなければ動かさない
    let whole : @core.Range = if by_rows {
      {
        start: { row: lo, col: 0, },
        end: { row: hi, col: @core.MAX_COLS - 1, },
      }
    } else {
      {
        start: { row: 0, col: lo, },
        end: { row: @core.MAX_ROWS - 1, col: hi, },
      }
    }
    guard edit.covers(whole) else { return Area(sheet, make(a, b)) }
    match edit.span(lo, hi) {
      Some((f, l)) =>
        if a.index <= b.index {
          Area(sheet, make({ ..a, index: f, }, { ..b, index: l, }))
        } else {
          Area(sheet, make({ ..a, index: l, }, { ..b, index: f, }))
        }
      None => Error(Ref)
    }
  }
  fn go(e : Expr) -> Expr {
    match e {
      Cell(sheet, a) if hits(sheet) =>
        match edit.cell({ row: a.row, col: a.col, }) {
          Some(c) => Cell(sheet, put(a, pos_of(c)))
          None => Error(Ref)
        }
      Area(sheet, Cells(a, b)) if hits(sheet) => {
        let (first, last) = if pos(a) <= pos(b) { (a, b) } else { (b, a) }
        let box : @core.Range = {
          start: {
            row: @cmp.minimum(a.row, b.row),
            col: @cmp.minimum(a.col, b.col),
          },
          end: {
            row: @cmp.maximum(a.row, b.row),
            col: @cmp.maximum(a.col, b.col),
          },
        }
        guard edit.covers(box) else { return e }
        match edit.span(pos(first), pos(last)) {
          Some((f, l)) =>
            if pos(a) <= pos(b) {
              Area(sheet, Cells(put(a, f), put(b, l)))
            } else {
              Area(sheet, Cells(put(a, l), put(b, f)))
            }
          None => Error(Ref)
        }
      }
      Area(sheet, Rows(a, b)) if hits(sheet) && by_rows =>
        line_area(sheet, a, b, (x, y) => Rows(x, y))
      Area(sheet, Cols(a, b)) if hits(sheet) && !by_rows =>
        line_area(sheet, a, b, (x, y) => Cols(x, y))
      Cell(_) | Area(_) => e
      // FIXME: 3D 参照は、並びの 1 枚のシートの行と列を足しても消しても動かさない。Excel が動かすかは確かめていない
      Ref3d(_) => e
      Unary(op, x) => Unary(op, go(x))
      Percent(x) => Percent(go(x))
      Binary(op, l, r) => Binary(op, go(l), go(r))
      Call(name, args) => Call(name, args.map(go))
      Apply(f, args) => Apply(go(f), args.map(go))
      Paren(x) => Paren(go(x))
      Union(xs) => Union(xs.map(go))
      Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Name(_)
      | SheetName(_, _)
      | External(_, _)
      | Structured(_)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing => e
    }
  }
  go(self)
}

///|
/// 行の編集に合わせて式の綴りを書き換える関数（@core.Workbook::apply_line_edit に渡す）。
/// 参照の変わらない式は、元の綴りのまま返す（綴りを作り直すと、空白や `_xlfn.` が変わり、書き戻しで変えたセルになるため）。
/// 読めない式は None。drow と dcol は、先に相対の参照を動かす行と列の数（条件付き書式と入力規則の式で、範囲の始まりが変わったとき）。
/// read は綴りを読む関数（読めなければ None）。読んだ結果を控えている呼び手（src/calc）が渡す。
pub fn line_edit_rewrite(
  edited : String,
  edit : @core.LineEdit,
  read~ : (String) -> Expr? = read_or_none,
) -> @core.FormulaRewrite {
  fn(text, home, drow, dcol) {
    guard read_rewritable(text, read) is Some(e) else { return None }
    let rebased = drow != 0 || dcol != 0
    let base = if rebased { e.map(x => x.shift(drow, dcol)) } else { e }
    let out = base.map(x => x.edit_lines(edit, home~, edited~))
    if !rebased && out == e {
      Some(text)
    } else {
      Some(out.to_formula())
    }
  }
}

///|
/// 式の値が、式のあるセルの位置で変わりうるか。引数の無い ROW() と COLUMN()、揮発性の関数を含む式。
/// 行の編集で動いた式のうち、計算し直すものを決めるのに使う。評価で決まる参照（OFFSET など）は、
/// 依存を作り直すと読む先を覚えていない式として src/calc が計算し直すので、ここでは見ない。
pub fn Expr::depends_on_position(self : Expr) -> Bool {
  if self.is_volatile() {
    return true
  }
  let mut found = false
  // FIXME: ROW と COLUMN を名前の文字列で見分けている。仕様（FnSpec）に「引数が無いと式のセルの位置を読む」を持たせて引く。
  // scripts/lint.sh の関数の名前の規則が、この 2 つだけを除いている
  self.each_node(e => {
    if e is Call(name, []) &&
      (name.to_upper() == "ROW" || name.to_upper() == "COLUMN") {
      found = true
    }
  })
  found
}

///|
/// 書き換える綴りを読む。読めなければ None。@core の書き換えは、セルの式にも定義された名前の式にも同じ関数を当てるので、
/// 名前の式の文法（parse_name）で読む。read は parse の結果を控えた読み方で、parse の読める綴りは parse_name でも
/// 1 つの式になるため、read で読めた綴りはそのまま使い、読めなかった綴りだけを parse_name で読み直す。
fn read_rewritable(text : String, read : (String) -> Expr?) -> NameFormula? {
  match read(text) {
    Some(e) => Some({ items: [e], })
    None => Some(parse_name(text)) catch { _ => None }
  }
}

///|
/// 綴りを読む。読めなければ None。line_edit_rewrite と move_rewrite の既定の読み方。
fn read_or_none(text : String) -> Expr? {
  Some(parse(text)) catch {
    _ => None
  }
}

///|
/// 式を (drow, dcol) ずらしたセルの式にする関数（@core.Workbook::apply_line_edit と fill_calculated_rows に渡す）。
/// ずらさないなら元の綴りのまま返す。読めない式は None。read は綴りを読む関数（line_edit_rewrite と同じ）。
pub fn formula_shift(
  read~ : (String) -> Expr? = read_or_none,
) -> @core.FormulaShift {
  fn(text, drow, dcol) {
    if drow == 0 && dcol == 0 {
      return Some(text)
    }
    // 行の編集の書き換え（line_edit_rewrite）と同じ読み方にする。書き換えで通った綴りは、ここでも読める
    read_rewritable(text, read).map(e => {
      e.map(x => x.shift(drow, dcol)).to_formula()
    })
  }
}
