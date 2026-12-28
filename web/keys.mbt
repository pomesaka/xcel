///|
/// キーの、DOM に触れない決まり。キーから動きを決める、押した位置からセルを決める、
/// 見せるためのスクロール量、PageUp と PageDown と ⌘矢印の行き先。main.mbt がこれを呼んで DOM に当てる。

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
/// 番号 first から last までを見せるためのスクロール量。長さ view に入りきらなければ first を見せる
/// （範囲の始まりに書く枠と選んだセルがあるため）。
fn scroll_to_show_span(
  axis : Axis,
  frozen : Int32,
  first : Int32,
  last : Int32,
  view : Double,
  cur : Double,
) -> Double {
  scroll_to_show(
    axis,
    frozen,
    first,
    view,
    scroll_to_show(axis, frozen, last, view, cur),
  )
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
