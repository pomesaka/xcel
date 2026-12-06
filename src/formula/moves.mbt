///|
/// 範囲の移動（@core.RangeMove）で、式の参照を書き換える。Excel の切り取りと貼り付けに合わせる。
/// - 元の範囲の中のセルを指す参照は、相対か絶対かに依らず、動いた先を指すように書き換える
/// - 範囲の参照（`A1:B5`）は、両端のセルを別々に動かす。両端が元の範囲の中なら範囲ごと動き、片方の端だけが中なら
///   範囲が伸び縮みする（`SUM(A1:A10)` の A10 を A15 へ移すと `SUM(A1:A15)`）。端でないセルだけを動かしても変えない
/// - 貼り付けで上書きされたセル（先の範囲のうち、元の範囲の外）を指す参照は #REF! にする。範囲の参照は、
///   全部が上書きされたセルのときだけ #REF! にする
/// - 列だけか行だけの範囲（`A:A`、`1:1`）は変えない
///
/// home は式のあるシート（シート名の無い参照が指す）、out_home は書き換えた式を置くシート。動く式で
/// to_sheet が from_sheet と違えば、シート名の無い参照のうち動かないものに home のシート名を付ける
/// （動かした式は、元と同じセルを指し続ける）。
/// 式自身の参照を変えないことと、上書きしたセルの #REF! は Microsoft の文書（Move or copy a formula、How to correct a #REF! error）で
/// 確かめた。範囲の両端の扱いは、文書に記述が無く、フォーラムの回答（Chandoo の forum、Microsoft Tech Community）に合わせた。
/// FIXME: 範囲の両端の扱いと、端だけが上書きされたときに範囲を変えないことを、Excel の実機で確かめていない
pub fn Expr::move_range(
  self : Expr,
  mv : @core.RangeMove,
  home~ : String,
  out_home~ : String,
) -> Expr {
  let resolve = (sheet : String?) => {
    match sheet {
      Some(s) => s
      None => home
    }
  }
  // 参照の指す先のシートが target のとき、out_home に置く式でのシート名
  let name_for = (sheet : String?, target : String) => {
    match sheet {
      Some(s) if s.to_lower() == target.to_lower() => Some(s)
      Some(_) => Some(target)
      None =>
        if target.to_lower() == out_home.to_lower() {
          None
        } else {
          Some(target)
        }
    }
  }
  let move_cell = (a : CellAddr, c : @core.CellRef) => {
    ..a,
    row: c.row,
    col: c.col,
  }
  fn go(e : Expr) -> Expr {
    match e {
      Cell(sheet, a) => {
        let target = resolve(sheet)
        match mv.moved(target, a.to_cell_ref()) {
          Some(c) => Cell(name_for(sheet, mv.to_sheet), move_cell(a, c))
          None =>
            if mv.overwritten(target, a.to_cell_ref()) {
              Error(Ref)
            } else {
              Cell(name_for(sheet, target), a)
            }
        }
      }
      Area(sheet, Cells(a, b)) => {
        let target = resolve(sheet)
        let r = @core.Range::{
          start: {
            row: @cmp.minimum(a.row, b.row),
            col: @cmp.minimum(a.col, b.col),
          },
          end: {
            row: @cmp.maximum(a.row, b.row),
            col: @cmp.maximum(a.col, b.col),
          },
        }
        let ma = mv.moved(target, a.to_cell_ref())
        let mb = mv.moved(target, b.to_cell_ref())
        match (ma, mb) {
          (Some(x), Some(y)) =>
            Area(
              name_for(sheet, mv.to_sheet),
              Cells(move_cell(a, x), move_cell(b, y)),
            )
          (None, None) =>
            if mv.overwritten_range(target, r) {
              Error(Ref)
            } else {
              Area(name_for(sheet, target), Cells(a, b))
            }
          // 端の片方だけが動く。範囲は 1 枚のシートの上にしか作れないので、別のシートへ移したときは変えない
          // FIXME: 別のシートへ端だけを移したときの Excel の扱いは確かめていない
          _ if !mv.same_sheet() => Area(name_for(sheet, target), Cells(a, b))
          _ => {
            let a2 = match ma {
              Some(x) => move_cell(a, x)
              None => a
            }
            let b2 = match mb {
              Some(y) => move_cell(b, y)
              None => b
            }
            Area(name_for(sheet, target), corners(a2, b2))
          }
        }
      }
      Area(sheet, r) => Area(name_for(sheet, resolve(sheet)), r)
      // FIXME: 3D 参照は、並びの 1 枚のシートの範囲を動かしても動かさない。Excel が動かすかは確かめていない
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
/// 範囲の移動に合わせて式の綴りを書き換える関数の組（@core.Workbook::apply_move に渡す）。
/// 参照の変わらない式は、元の綴りのまま返す（綴りを作り直すと、空白や `_xlfn.` が変わり、書き戻しで変えたセルになるため）。
/// 読めない式は None。drow と dcol は、先に相対の参照を動かす行と列の数（条件付き書式と入力規則の式で、範囲の始まりが変わったとき）。
/// read は綴りを読む関数（line_edit_rewrite と同じ）。
pub fn move_rewrite(
  mv : @core.RangeMove,
  read~ : (String) -> Expr? = read_or_none,
) -> @core.MoveRewrite {
  let make = (moving : Bool) => {
    fn(text : String, home : String, drow : Int32, dcol : Int32) -> String? {
      guard read_rewritable(text, read) is Some(e) else { return None }
      let rebased = drow != 0 || dcol != 0
      let base = if rebased { e.map(x => x.shift(drow, dcol)) } else { e }
      let out_home = if moving { mv.to_sheet } else { home }
      let out = base.map(x => x.move_range(mv, home~, out_home~))
      if !rebased && out == e {
        Some(text)
      } else {
        Some(out.to_formula())
      }
    }
  }
  { stay: make(false), moving: make(true), }
}

///|
/// 2 つの端から、左上と右下に並べた範囲を作る。行の絶対参照の印は行に、列の印は列に付けたまま並べる。
fn corners(a : CellAddr, b : CellAddr) -> AreaRef {
  let (r0, ra0, r1, ra1) = if a.row <= b.row {
    (a.row, a.row_abs, b.row, b.row_abs)
  } else {
    (b.row, b.row_abs, a.row, a.row_abs)
  }
  let (c0, ca0, c1, ca1) = if a.col <= b.col {
    (a.col, a.col_abs, b.col, b.col_abs)
  } else {
    (b.col, b.col_abs, a.col, a.col_abs)
  }
  Cells({ row: r0, col: c0, row_abs: ra0, col_abs: ca0, }, {
    row: r1,
    col: c1,
    row_abs: ra1,
    col_abs: ca1,
  })
}
