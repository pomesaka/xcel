///|
/// 同じ式をずらして多くのセルで評価するとき（条件付き書式と入力規則）の控え。式の部分木のうち、ずらしの行だけ、
/// 列だけで決まるもの、ずらしに依らないものを、行ごと、列ごと、1 回だけ計算して使い回す（`CF$3>=$O5` の
/// `CF$3` を含む比べは列ごと、`$O5<>""` は行ごと）。
///
/// 控えの値は、作った後にブックの値が変わると古くなる。1 つの控えは、値の変わらない 1 回の評価の一続き（塊の描画、
/// `xcel cf` の 1 回）の間だけ使い、書き込みの後は作り直す。
///
/// 依存の決め方（保守的に「両方」に倒し、控えない）:
/// - 1 つのセルの参照は、相対の行と列に依る。2 つ以上のセルの範囲（3D 参照、範囲の和も）は、暗黙の交差（scalar）が
///   評価するセルの位置を読むので「両方」
/// - 参照を返しうる関数（reference_functions。OFFSET($A$1,0,0,5) は 1 つのセルの引数から範囲を作る）と `:` の演算子も、
///   範囲になりうるので「両方」
/// - 評価するセルの位置か、評価のたびに違う値を読む関数（position_functions）と、定義された名前、LET と LAMBDA が
///   束縛した名前（Name と、実装した関数でない名前の呼び出し）、Apply は「両方」。LET と LAMBDA の中は子も控えない
pub struct ShiftMemo {
  /// 控える部分木（物として同じもので引く）。「両方」でない最も大きい部分木のうち、値を計算する節（関数、演算子）
  priv nodes : Array[Expr]
  /// nodes と同じ並びの依存
  priv axes : Array[ShiftAxis]
  /// nodes と同じ並びの、キー（ShiftMemo::key）から 1 つの値
  priv values : Array[Map[Int32, Val]]
}

///|
#derive(Eq)
priv enum ShiftAxis {
  /// ずらしに依らない
  Fixed
  /// ずらしの行だけに依る
  RowOnly
  /// ずらしの列だけに依る
  ColOnly
  /// 両方に依るか、決められない
  Both
}

///|
/// 評価するセルの位置か、評価のたびに違う値を読む関数。引数があっても「両方」にする（ROW(A1) は控えられるが、まれなので分けない）。
let position_functions : Array[String] = [
  "ROW", "COLUMN", "CELL", "RAND", "RANDBETWEEN", "RANDARRAY",
]

///|
/// 式を読んで、控える部分木を決める。控えるものが無ければ、評価は控えを見ずに進む。
pub fn ShiftMemo::new(expr : Expr) -> ShiftMemo {
  let memo = { nodes: [], axes: [], values: [], }
  let implemented = implemented_function_names()
  let axis = memo.collect(expr, implemented)
  memo.keep(expr, axis)
  memo
}

///|
/// 部分木の依存を返し、控える部分木を nodes に足す。子が控えられても、親が「両方」でなければ親だけを控える
/// （collect は子から先に決めるので、親を足すときに、その下で足した子を外す）。
fn ShiftMemo::collect(
  self : ShiftMemo,
  e : Expr,
  implemented : Array[String],
) -> ShiftAxis {
  let start = self.nodes.length()
  let axis = match e {
    Number(_)
    | Text(_)
    | Bool(_)
    | Error(_)
    | ArrayConst(_)
    | Missing
    | OptionalParam(_) => Fixed
    Cell(_, a) => axis_of(!a.row_abs, !a.col_abs)
    Area(_, _) | Ref3d(_, _) | Union(_) | Name(_) | Apply(_, _) => {
      // 中の部分木は控えられることがあるので、子は見る
      if e is (Union(xs) | Apply(_, xs)) {
        for x in xs {
          self.keep(x, self.collect(x, implemented))
        }
      }
      Both
    }
    Unary(_, x) | Percent(x) | Paren(x) => self.collect(x, implemented)
    Binary(_, a, b) => {
      let ka = self.collect(a, implemented)
      let kb = self.collect(b, implemented)
      let own = if e is Binary(Range, _, _) { Both } else { join(ka, kb) }
      // 行だけと列だけを合わせた節も「両方」になる（V$3+7>$O5）
      if own == Both {
        self.keep(a, ka)
        self.keep(b, kb)
      }
      own
    }
    Call(name, args) => {
      let kinds = args.map(x => self.collect(x, implemented))
      // LET と LAMBDA の中は、束縛した名前が外の関数の名前を隠しうるので、子も控えない
      if name == "LET" || name == "LAMBDA" {
        self.nodes.truncate(start)
        self.axes.truncate(start)
        self.values.truncate(start)
        return Both
      }
      let own = if position_functions.contains(name) ||
        reference_functions.contains(name) ||
        !implemented.contains(name) {
        Both
      } else {
        kinds.fold(init=Fixed, join)
      }
      if own == Both {
        for i, x in args {
          self.keep(x, kinds[i])
        }
      }
      own
    }
  }
  // 親が「両方」でなければ、子の控えは親の控えに含まれるので外す
  if axis != Both {
    self.nodes.truncate(start)
    self.axes.truncate(start)
    self.values.truncate(start)
  }
  axis
}

///|
/// 「両方」でない、値を計算する節を控えに足す。参照と定数だけの節は、引くのが安いので足さない。
fn ShiftMemo::keep(self : ShiftMemo, e : Expr, axis : ShiftAxis) -> Unit {
  guard axis != Both else { return }
  match e {
    Call(_, _) | Binary(_, _, _) | Unary(_, _) | Percent(_) | Paren(_) => {
      self.nodes.push(e)
      self.axes.push(axis)
      self.values.push(Map([]))
    }
    _ => ()
  }
}

///|
fn axis_of(row : Bool, col : Bool) -> ShiftAxis {
  match (row, col) {
    (false, false) => Fixed
    (true, false) => RowOnly
    (false, true) => ColOnly
    (true, true) => Both
  }
}

///|
fn join(a : ShiftAxis, b : ShiftAxis) -> ShiftAxis {
  match (a, b) {
    (Fixed, x) | (x, Fixed) => x
    (RowOnly, RowOnly) => RowOnly
    (ColOnly, ColOnly) => ColOnly
    _ => Both
  }
}

///|
/// e が控える部分木なら、その位置。
fn ShiftMemo::find(self : ShiftMemo, e : Expr) -> Int32? {
  for i, n in self.nodes {
    if physical_equal(n, e) {
      return Some(i)
    }
  }
  None
}

///|
/// 控えのキー。依存する方のずらしと、配列として評価しているか（同じ部分木でも、配列の中では値が違いうる）。
fn ShiftMemo::key(self : ShiftMemo, i : Int32, ctx : Ctx) -> Int32 {
  let shift = match self.axes[i] {
    RowOnly => ctx.drow
    ColOnly => ctx.dcol
    Fixed | Both => 0
  }
  shift * 2 + (if ctx.array { 1 } else { 0 })
}

///|
/// 控えのある部分木なら、控えの値を返すか、計算して控える。1 つの値でない結果（範囲、配列、関数）は控えない。
fn ShiftMemo::eval(self : ShiftMemo, e : Expr, ctx : Ctx) -> Val {
  guard self.find(e) is Some(i) else { return eval_node(e, ctx) }
  let key = self.key(i, ctx)
  if self.values[i].get(key) is Some(v) {
    return v
  }
  let v = eval_node(e, ctx)
  if v is Scalar(_) {
    self.values[i].set(key, v)
  }
  v
}

///|
/// 控える部分木の数（テストで、決め方を確かめるのに使う）。
pub fn ShiftMemo::size(self : ShiftMemo) -> Int32 {
  self.nodes.length()
}
