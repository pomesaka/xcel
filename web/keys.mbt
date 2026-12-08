///|
/// キーと選ぶセルの、DOM に触れない決まり。キーから動きを決める、選んだセルを動かす、
/// 押した位置からセルを決める、見せるためのスクロール量。main.mbt がこれを呼んで DOM に当てる。

///|
/// キーを押したときの動き。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum KeyAction {
  /// 選んだセルを動かす（行, 列）。範囲は選んだセル 1 つに縮める。
  Move(Int32, Int32)
  /// Enter と Tab で、打つ先を次へ送る（行, 列）。範囲を選んでいれば範囲を残し、範囲の中で送る（next_in_range）。
  Advance(Int32, Int32)
  /// 範囲の起点を残して、選んだセルを動かす（Shift と矢印）。
  Extend(Int32, Int32)
  /// 編集を確定して、打つ先を Advance と同じく次へ送る。
  Commit(Int32, Int32)
  /// 編集中の文字の caret の位置に改行を入れる（Excel の Alt+Enter。Mac は ⌥Enter か ⌃⌥Enter）。
  NewLine
  /// 編集を取り消す（書かない）。
  Cancel
  /// 今の中身で編集を始める（F2）。
  Edit
  /// 選んだセルの中身を消す。
  Clear
  Undo
  Redo
  /// 選んだ範囲の太字を切り替える（⌘B）。
  Bold
  /// 開いたファイルに保存する（⌘S）。打っている途中は保存せず、確定を頼む
  Save
  /// オートフィルターを付けるか外す（⌘⇧L。Excel と同じ）
  ToggleFilter
  /// ⌘A。値の続く範囲を選び、もう一度でシートの全部を選ぶ（Excel と同じ。select_all_range）
  SelectAll
  /// 検索の面を開く（⌘F）。true は置換の行も出す（⌘H か Ctrl+H）。
  Find(Bool)
  /// 上の帯（シートのタブ）へ focus を移す（Excel の F6）。格子の中では Tab がセルを動かすので、キーだけで帯へ出る道。
  FocusBand
  /// ⌘矢印。その向きへ値の端まで動く（端はサーバーの GET /api/edge が決める）。true なら範囲を広げる（⌘⇧矢印）。
  Edge(@view.EdgeDir, Bool)
  /// Home。行の先頭の列へ。true なら範囲を広げる。
  RowStart(Bool)
  /// ⌘Home。A1 か、固定があれば固定の外の左上へ（sheet_start）。true なら範囲を広げる。
  SheetStart(Bool)
  /// PageUp と PageDown（行）、⌥ を押しながらなら列。(行, 列) の向きへ 1 画面分動く（page_index）。true なら範囲を広げる。
  Page(Int32, Int32, Bool)
  /// 何もしない（ブラウザの既定の動きに任せる。文字を打てば編集が始まる）。
  Pass
}

///|
/// 押したキーの動き。key は KeyboardEvent.key、shift と cmd（Mac の ⌘ か Ctrl）と alt（⌥）は修飾キー。
/// editing は、セルか数式バーで編集している間。
fn key_action(
  key : String,
  shift : Bool,
  cmd : Bool,
  editing : Bool,
  alt~ : Bool = false,
) -> KeyAction {
  let back = if shift { -1 } else { 1 }
  if editing {
    return match key {
      "Enter" if alt => NewLine
      "Enter" => Commit(back, 0)
      "Tab" => Commit(0, back)
      "Escape" => Cancel
      // 書式は打っている文字を変えないので、編集の間も当てる（Excel と同じ）
      "b" | "B" if cmd && !shift => Bold
      // ブラウザの「ページを保存」を出さない
      "s" | "S" if cmd && !shift => Save
      _ => Pass
    }
  }
  if cmd {
    return match key {
      "ArrowUp" => Edge(Up, shift)
      "ArrowDown" => Edge(Down, shift)
      "ArrowLeft" => Edge(Left, shift)
      "ArrowRight" => Edge(Right, shift)
      "Home" => SheetStart(shift)
      "z" | "Z" => if shift { Redo } else { Undo }
      "y" | "Y" => Redo
      "b" | "B" if !shift => Bold
      "s" | "S" if !shift => Save
      "l" | "L" if shift => ToggleFilter
      "a" | "A" if !shift => SelectAll
      "f" | "F" if !shift => Find(false)
      "h" | "H" if !shift => Find(true)
      _ => Pass
    }
  }
  let arrow = fn(dr, dc) { if shift { Extend(dr, dc) } else { Move(dr, dc) } }
  match key {
    "ArrowUp" => arrow(-1, 0)
    "ArrowDown" => arrow(1, 0)
    "ArrowLeft" => arrow(0, -1)
    "ArrowRight" => arrow(0, 1)
    "Home" => RowStart(shift)
    "PageUp" => if alt { Page(0, -1, shift) } else { Page(-1, 0, shift) }
    "PageDown" => if alt { Page(0, 1, shift) } else { Page(1, 0, shift) }
    "Enter" => Advance(back, 0)
    "Tab" => Advance(0, back)
    "F2" => Edit
    "F6" => FocusBand
    "Delete" | "Backspace" => Clear
    _ => Pass
  }
}

///|
/// 番号 i から d（-1、0、1）の向きへ 1 つ進んだ番号。大きさ 0 の行と列（非表示）は飛ばし、端の外へは出ない。
/// d が 0 なら i のまま（i が非表示でも、飛ばす先を探さない）。
fn step_index(axis : Axis, i : Int32, d : Int32) -> Int32 {
  // 下の while は d が 0 だと進まず、i が非表示なら止まらない
  if d == 0 {
    return i
  }
  let n = axis.count()
  let mut j = i + d
  while j >= 0 && j < n && axis.size(j) == 0.0 {
    j += d
  }
  if j < 0 || j >= n {
    i
  } else {
    j
  }
}

///|
/// PageUp と PageDown。番号 i から d（-1 か 1）の向きへ、見える長さ view だけ進んだ番号。
/// 行の高さがまちまちでも、位置で view だけ進んだ所の行にする。非表示の行には止まらず、端の外へは出ない。
/// 固定した先頭 frozen 個の外から戻るときは、固定の中へは入らない。view が 1 つの行より短くても、1 つは進む。
fn page_index(
  axis : Axis,
  frozen : Int32,
  i : Int32,
  view : Double,
  d : Int32,
) -> Int32 {
  let n = axis.count()
  if n == 0 {
    return i
  }
  let target = axis.start(i) + d.to_double() * view
  let mut j = axis.index_at(target)
  // 上へは、途中で切れる行（始まりが target より上）を数えない。下へ進む数と同じにする（PageDown の後の PageUp で戻る）
  if d < 0 && target > 0.0 && axis.start(j) < target {
    j = step_index(axis, j, 1)
  }
  if d < 0 && i >= frozen && j < frozen {
    j = frozen
  }
  // 端に寄せた先が非表示なら、戻って見える番号にする
  while j != i && axis.size(j) == 0.0 {
    j -= d
  }
  if j == i {
    step_index(axis, i, d)
  } else {
    j
  }
}

///|
/// ⌘矢印の返事（GET /api/edge の行き先 to）で次に選ぶもの。画面の格子は値のある範囲の少し先までしか無いので、
/// 格子の外は最後の見える行と列で切る。wide（⌘⇧矢印）なら打つ先を残して動く角を、そうでなければ行き先を選ぶ
/// （結合の中なら左上）。返すのは次の Selection と、見えるようにスクロールするセル。
fn edge_landing(
  sel : Selection,
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  to : @core.CellRef,
  wide : Bool,
) -> (Selection, @core.CellRef) {
  let cut = fn(axis : Axis, i : Int32) {
    let n = axis.count()
    if i < n {
      return i
    }
    let mut j = n - 1
    while j > 0 && axis.size(j) == 0.0 {
      j -= 1
    }
    j
  }
  let p : @core.CellRef = { row: cut(rows, to.row), col: cut(cols, to.col), }
  if wide {
    (sel.widen_to(p), p)
  } else {
    let next = Selection::at(merges, p)
    (next, next.cursor)
  }
}

///|
/// 番号 from から後ろで、最初の見える（大きさが 0 でない）番号。無ければ 0。
fn first_visible(axis : Axis, from : Int32) -> Int32 {
  let mut i = from
  while i < axis.count() && axis.size(i) == 0.0 {
    i += 1
  }
  if i >= axis.count() {
    0
  } else {
    i
  }
}

///|
/// ⌘Home の行き先。固定の外で最初の見える行と列（固定が無ければ A1。A1 が非表示なら次の見える行と列）。
/// 固定の外に見える行か列が無ければ、その向きは 0。
fn sheet_start(
  rows : Axis,
  cols : Axis,
  freeze_rows : Int32,
  freeze_cols : Int32,
) -> @core.CellRef {
  {
    row: first_visible(rows, freeze_rows),
    col: first_visible(cols, freeze_cols),
  }
}

///|
/// 選んだセル from を (dr, dc) だけ動かした先。結合したセルからは、結合の端から出る。
/// 行き先が結合の中なら、結合の左上にする。
fn move_cell(
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  from : @core.CellRef,
  dr : Int32,
  dc : Int32,
) -> @core.CellRef {
  let { row: r, col: c, } = from
  let (from_r, from_c) = match merge_at(merges, r, c) {
    Some(m) =>
      (if dr > 0 { m.r1 } else { m.r0 }, if dc > 0 { m.c1 } else { m.c0 })
    None => (r, c)
  }
  let nr = if dr == 0 { r } else { step_index(rows, from_r, dr) }
  let nc = if dc == 0 { c } else { step_index(cols, from_c, dc) }
  // 動けなかった向きは元のセルのまま（結合の端に寄せない）
  let nr = if dr != 0 && nr == from_r { r } else { nr }
  let nc = if dc != 0 && nc == from_c { c } else { nc }
  merge_origin(merges, { row: nr, col: nc, })
}

///|
/// 範囲 m の中で、打つ先 from を Enter（dr が ±1）か Tab（dc が ±1）で送った先。Excel と同じ順に送る。
/// Enter は列の中を下へ、範囲の下の端を越えたら次の列の上へ、最後の列を越えたら最初の列へ戻る。Tab は行の中を右へ同じく回る。
/// 非表示の行と列のセル、結合の左上でないセルは飛ばす。範囲が 1 つのセルか 1 つの結合なら None（範囲の外へふつうに動く）。
fn next_in_range(
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  m : Merge,
  from : @core.CellRef,
  dr : Int32,
  dc : Int32,
) -> @core.CellRef? {
  let { row: r, col: c, } = from
  if (m.r0 == m.r1 && m.c0 == m.c1) || merges.iter().any(x => x == m) {
    return None
  }
  let height = m.r1 - m.r0 + 1
  let width = m.c1 - m.c0 + 1
  let total = height.to_int64() * width.to_int64()
  // 範囲のセルを送る順に並べたときの位置。Enter は列ごと、Tab は行ごと
  let by_col = dr != 0
  let d = if dr != 0 { dr } else { dc }
  let pos = fn(r : Int32, c : Int32) -> Int64 {
    if by_col {
      (c - m.c0).to_int64() * height.to_int64() + (r - m.r0).to_int64()
    } else {
      (r - m.r0).to_int64() * width.to_int64() + (c - m.c0).to_int64()
    }
  }
  let mut p = pos(r, c)
  // 1 周しても見つからなければ（全部が非表示か結合の中）、動かない。
  // 列全体を選んで非表示の行が続くと 1 周が長いので、飛ばす数に上限を置く
  let tries = @cmp.minimum(total, 1000000L)
  for _ in 0L..<tries {
    p = (p + d.to_int64() + total) % total
    let (nr, nc) = if by_col {
      (
        m.r0 + (p % height.to_int64()).to_int(),
        m.c0 + (p / height.to_int64()).to_int(),
      )
    } else {
      (
        m.r0 + (p / width.to_int64()).to_int(),
        m.c0 + (p % width.to_int64()).to_int(),
      )
    }
    if rows.size(nr) == 0.0 || cols.size(nc) == 0.0 {
      continue
    }
    match merge_at(merges, nr, nc) {
      Some(x) if x.r0 != nr || x.c0 != nc => continue
      _ => return Some({ row: nr, col: nc, })
    }
  }
  Some(from)
}

///|
/// 画面の上の位置 pos（格子の左上からのピクセル）にある番号。見出しの上なら None。
/// frozen 個までは固定でスクロールしない。それより後ろはスクロール量 scroll だけずらす。
fn hit_index(
  axis : Axis,
  frozen : Int32,
  gutter : Double,
  scroll : Double,
  pos : Double,
) -> Int32? {
  if pos < gutter || axis.count() == 0 {
    return None
  }
  let p = pos - gutter
  if p < axis.start(frozen) {
    Some(axis.index_at(p))
  } else {
    Some(axis.index_at(p + scroll))
  }
}

///|
/// 番号 i を見せるためのスクロール量。固定した部分（frozen_px）の後ろ、長さ view の中に収まるよう、cur から最小限だけ動かす。
/// 固定した番号はスクロールに依らず見えるので cur のまま。格子より先の番号は最後の番号にする（選ぶ側も格子の端に
/// 丸める。select_in_grid）。
fn scroll_to_show(
  axis : Axis,
  frozen : Int32,
  i : Int32,
  view : Double,
  cur : Double,
) -> Double {
  let i = @cmp.minimum(i, axis.count() - 1)
  if i < frozen {
    return cur
  }
  let fpx = axis.start(frozen)
  let s = axis.start(i) - fpx
  let e = axis.start(i + 1) - fpx
  let room = view - fpx
  if s < cur {
    s
  } else if e > cur + room {
    @cmp.minimum(s, e - room)
  } else {
    cur
  }
}

///|
/// 格子の長さが view + delta から view に変わった後のスクロール量。変わる前に番号 i が丸ごと見えていたら、
/// 見えるまま最小限だけ動かす。見えていなければ、人がよそを見ているので cur のまま。
/// 帯に知らせが出て高くなると、格子の上端が下がって下の端の行が隠れるため。
fn scroll_to_keep(
  axis : Axis,
  frozen : Int32,
  i : Int32,
  view : Double,
  delta : Double,
  cur : Double,
) -> Double {
  if scroll_to_show(axis, frozen, i, view + delta, cur) != cur {
    return cur
  }
  scroll_to_show(axis, frozen, i, view, cur)
}

///|
/// 番号 i を、長さ view の固定した部分（frozen）の後ろの真ん中に置くスクロール量。固定した番号は cur のまま。
/// 格子より先の番号は最後の番号にする（scroll_to_show と同じ）。
fn scroll_to_center(
  axis : Axis,
  frozen : Int32,
  i : Int32,
  view : Double,
  cur : Double,
) -> Double {
  let i = @cmp.minimum(i, axis.count() - 1)
  if i < frozen {
    return cur
  }
  let fpx = axis.start(frozen)
  let size = axis.start(i + 1) - axis.start(i)
  @cmp.maximum(0.0, axis.start(i) - fpx - (view - fpx - size) / 2.0)
}

///|
/// 選んだ範囲（両端を含む行と列）。起点のセル (ar, ac) と選んだセル (r, c) を角にした長方形を、
/// 一部でも重なる結合の全体が入るまで広げる（Excel と同じく、結合を途中で切る範囲は選べない）。
fn selection_range(
  merges : Array[Merge],
  ar : Int32,
  ac : Int32,
  r : Int32,
  c : Int32,
) -> Merge {
  let mut r0 = @cmp.minimum(ar, r)
  let mut r1 = @cmp.maximum(ar, r)
  let mut c0 = @cmp.minimum(ac, c)
  let mut c1 = @cmp.maximum(ac, c)
  let mut grew = true
  while grew {
    grew = false
    for m in merges {
      if m.meets({ r0, c0, r1, c1, }) {
        if m.r0 < r0 || m.r1 > r1 || m.c0 < c0 || m.c1 > c1 {
          r0 = @cmp.minimum(r0, m.r0)
          r1 = @cmp.maximum(r1, m.r1)
          c0 = @cmp.minimum(c0, m.c0)
          c1 = @cmp.maximum(c1, m.c1)
          grew = true
        }
      }
    }
  }
  { r0, c0, r1, c1, }
}

///|
/// 範囲の番地（1 つのセルか 1 つの結合なら B3、ほかは B3:D5）。行を丸ごと選んでいれば 3:5、列なら C:E（Excel と同じ）。
/// n_rows、n_cols は格子の行と列の数（丸ごとかを whole_lines で決める）。全部を選んでいれば B3:D5 の形にする。
fn range_address(
  merges : Array[Merge],
  m : Merge,
  n_rows : Int32,
  n_cols : Int32,
) -> String {
  match (whole_lines(m, Rows, n_cols), whole_lines(m, Cols, n_rows)) {
    (Some((a, b)), None) => return "\{a + 1}:\{b + 1}"
    (None, Some((a, b))) =>
      return @core.col_to_letters(a) + ":" + @core.col_to_letters(b)
    _ => ()
  }
  // 1 つのセルの範囲は to_a1 が B3 の形にする。1 つの結合だけを左上の番地にする
  if merges.iter().any(x => x == m) {
    m.top_left().to_a1()
  } else {
    core_range(m).to_a1()
  }
}

///|
/// 行か列の編集の後の、選んでいた番号（編集の軸の行か列）。消えた行か列なら、消した所のすぐ後に来たもの（Excel と同じ）にし、
/// それがシートの外なら最後にする。count は編集の後の行か列の数。
fn shift_selected(edit : @core.LineEdit, i : Int32, count : Int32) -> Int32 {
  let r = match (edit.index(i), edit) {
    (Some(r), _) => r
    (None, Delete(at~, ..)) => at
    // 挿入で None になるのは、ずれた先がシートの外のときだけ。最後に寄せる
    (None, Insert(..)) => count - 1
  }
  @cmp.maximum(0, @cmp.minimum(r, count - 1))
}
