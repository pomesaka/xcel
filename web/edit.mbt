///|
/// 画面でセルを直すときの、DOM に触れない決まり。キーから動きを決める、選んだセルを動かす、
/// 押した位置からセルを決める、見せるためのスクロール量、元に戻すの列。main.mbt がこれを呼んで DOM に当てる。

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
    (sel.widen_to(p.row, p.col), p)
  } else {
    let next = Selection::at(merges, p.row, p.col)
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
/// 書式を変えた 1 つのセル。before と after は書式の番号（POST /api/format の返事の style_before と style_after）。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Restyled {
  at : @core.CellRef
  before : Int32
  after : Int32
}

///|
/// 元に戻すの 1 歩。書き込みか書式の変更の 1 回の分で、どちらも変えたセルごとの前と後を持つ。
/// 戻すときは、その種類の口へ、後の中身を期待（expect）として付けて前の中身を送る。ほかで変わったセルはサーバーが戻さない。
priv enum Step {
  /// 値と式の書き込み（POST /api/set の返事の written）。fit は、書いた文字に合わせて行を伸ばした（POST /api/rows/height の
  /// fit）高さの歩で、値と同じ 1 歩で戻す。元に戻すは高さを戻してから値を、やり直すは値を書いてから高さを送る。
  /// 高さの本文は行の番号を持つので、並びが古くなれば pop_sendable が、シートの編集では apply_sheet_edit が fit だけを外し、
  /// 値の歩は残す
  Write(WriteStep)
  /// 書式の変更（POST /api/format の返事の formatted）。
  Format(sheet~ : String, restyled~ : Array[Restyled])
  /// 範囲の移動（⌘X と ⌘V）。持つのは POST /api/move の返事の undo（逆向きの移動の本文）で、戻すときはそのまま送る。
  /// undo は上書きするセルの期待（expect）を持ち、移動の後に変わっていればサーバーが 409 で断る。
  Move(@view.MoveBody)
  /// オートフィルターの条件の変更（▼ のメニュー）。持つのは POST /api/autofilter の返事の before に sheet を足した本文で、
  /// 戻すときはそのまま送る（条件を当て直さず、前の行の隠れを置く）。行の番号を持つので、そのシートの行の編集で捨てる
  Filter(sheet~ : String, body~ : Json)
  /// 並べ替え（▼ のメニューと右クリックのメニュー）。持つのは POST /api/sort の返事の undo（逆の並びの本文）で、戻すときは
  /// そのまま送る。undo の base は並べた後の版で、その後に番地のずれる編集があればサーバーが 409 で断る
  Sort(@view.SortBody)
  /// 行と列の挿入、削除、隠す、大きさ（見出しのメニューとドラッグ）。送る本文の並びを持ち、戻すときは順に送る。
  /// 行の番号を持つので、そのシートのほかの行の編集で捨てる
  Lines(LineStep)
}

///|
/// 値と式の書き込みの 1 歩（Step::Write）。組むのは write_step_of_reply だけで、ほかは { ..w, … } で欄を替える。
priv struct WriteStep {
  sheet : String
  written : Array[@view.Written]
  /// written を返した書き込みの版。戻す本文の undoes に入れ、サーバーがその書き込みの前の変更の記録を書き戻す
  version : Int32
  fit : LineStep?
}

///|
/// POST /api/set の返事から書き込みの 1 歩を作る。1 つも書いていなければ None。
fn write_step_of_reply(reply : Json) -> WriteStep? {
  let (sheet, written) = @view.written_of_reply(reply)
  guard !written.is_empty() && field(reply, "version") is Some(Number(v, ..)) else {
    return None
  }
  Some({ sheet, written, version: v.to_int(), fit: None, })
}

///|
/// 行と列の 1 歩。undo と redo は (口, 本文) の並び。本文の base は、作った返事の版か、戻した返事の版。
priv struct LineStep {
  sheet : String
  undo : Array[(String, Json)]
  redo : Array[(String, Json)]
  /// 本文の番地の並びの版（番地のずれる編集の版）。挿入と削除は作った（か戻した）返事の版、隠すと大きさは作ったときに知っていた最後の
  /// 番地のずれる編集の版（App の layout）。pop_sendable が、今の並びと同じかをこれで見る
  layout : Int32
}

///|
/// 本文の sheet と base を替える。
fn with_sheet_base(body : Json, sheet : String, base : Int32) -> Json {
  guard body is Object(o) else { return body }
  let o = o.copy()
  o["sheet"] = Json::string(sheet)
  o["base"] = Json::number(base.to_double())
  Json::object(o)
}

///|
/// 行と列の挿入か削除の返事の undo（サーバーが作る逆の本文）を、送る口と組にする。挿入の undo は削除の口へ、
/// 削除の undo は挿入の口へ送る（削除の undo は deleted を持ち、サーバーの控えで消えたものを書き戻す）。
/// undo が null（戻せない削除）か、挿入と削除の返事でなければ None。
fn reverse_of_reply(reply : Json) -> (String, Json)? {
  guard field(reply, "undo") is Some(Object(_) as undo) &&
    field(reply, "edit") is Some(e) &&
    @view.parse_line_edit(e) is Ok(edit) else {
    return None
  }
  let back : @core.LineEdit = match edit {
    Insert(axis~, at~, count~, across~) => Delete(axis~, at~, count~, across~)
    Delete(axis~, at~, count~, across~) => Insert(axis~, at~, count~, across~)
  }
  Some((@view.line_route(back).path(), undo))
}

///|
/// 行と列の口の返事から 1 歩を作る。path は送った口、body は送った本文。
/// 隠すは返事の before（expect 付き）を 1 つずつ戻す本文に、大きさは before を範囲の並びにした 1 つの本文に、挿入と削除は
/// 返事の undo（reverse_of_reply）にする。
/// 戻せない削除（undo が null）と、何も変わらなかった（版が本文の base から上がらない）ときは None。layout は、隠すと大きさの歩の
/// 並びの版（LineStep）。
fn line_step_of_reply(
  path : String,
  body : Json,
  reply : Json,
  layout~ : Int32 = 0,
) -> LineStep? {
  guard field(reply, "sheet") is Some(String(sheet)) &&
    field(reply, "version") is Some(Number(v, ..)) else {
    return None
  }
  let made = v.to_int()
  // 本文の base（読んだ版）から版が上がっていなければ、何も変えていない。返事の before は書いた範囲を全部並べるので、
  // 同じ大きさの書き直しでも空でなく、歩を積むと何も戻らない ⌘Z が 1 回挟まる
  if field(body, "base") is Some(Number(b, ..)) && b.to_int() == made {
    return None
  }
  let redo = [(path, with_sheet_base(body, sheet, made))]
  if field(reply, "edit") is Some(_) {
    return reverse_of_reply(reply).map(u => {
      sheet,
      undo: [u],
      redo,
      layout: made,
    })
  }
  guard field(reply, "before") is Some(Array(items)) && !items.is_empty() else {
    return None
  }
  // 大きさの before は範囲の並びの本文 1 つで戻す（どれかの範囲だけが戻る歩にしない）。隠すは 1 つずつ送る
  let undo = match @view.Route::parse(Post, path) {
    Some(Size(axis)) => {
      let back : Map[String, Json] = { "sheet": Json::string(sheet) }
      back[@view.size_list_key(axis)] = Json::array(items)
      [(path, with_sheet_base(Json::object(back), sheet, made))]
    }
    _ => items.map(it => (path, with_sheet_base(it, sheet, made)))
  }
  Some({ sheet, undo, redo, layout, })
}

///|
/// 1 歩を変える口。口ごとの URL、断られたときの文、返事の読み方をここに寄せる。
priv enum Api {
  /// POST /api/set（値と式の書き込み）
  SetApi
  /// POST /api/format（書式）
  FormatApi
  /// POST /api/move（範囲の移動）
  MoveApi
  /// POST /api/move で、移動を元に戻すかやり直す（口は同じで、断られたときの文が違う）
  MoveBackApi
  /// POST /api/autofilter（▼ のメニューの条件と、その元に戻す）
  FilterApi
  /// POST /api/sort（並べ替えと、その元に戻す）
  SortApi
}

///|
fn Api::path(self : Api) -> String {
  match self {
    SetApi => @view.Route::Set.path()
    FormatApi => @view.Route::Format.path()
    MoveApi | MoveBackApi => @view.Route::Move.path()
    FilterApi => @view.Route::AutoFilter.path()
    SortApi => @view.Route::Sort.path()
  }
}

///|
/// 断られたときに帯に出す文。why はサーバーの error。
fn Api::fail_text(self : Api, status : Int32, why : String) -> String {
  match self {
    SetApi =>
      "書けなかった（\{status}）: " +
      why +
      "。F2 で打った文字から直して、Enter で打ち直す"
    FormatApi => "書式を変えられなかった（\{status}）: " + why
    MoveApi =>
      "動かせなかった（\{status}）: " +
      why +
      "。もう一度切り取ってから貼る"
    // 409 は、移動の後に戻す先が変わったときのほか、戻す間に結合されたなどで動かせないときにも返る。理由は why に任せる
    MoveBackApi => "移動を戻せなかった（\{status}）: " + why
    FilterApi =>
      "フィルターを変えられなかった（\{status}）: " +
      why +
      (if status == 409 { "。▼ から開き直す" } else { "" })
    SortApi => "並べ替えられなかった（\{status}）: " + why
  }
}

///|
/// この 1 歩を戻すときに送る口。
fn Step::api(self : Step) -> Api {
  match self {
    Write(_) => SetApi
    Format(..) => FormatApi
    Move(_) => MoveBackApi
    Filter(..) => FilterApi
    Sort(_) => SortApi
    // 行と列の歩は口を本文ごとに持ち、send_lines が送る（ここの口は使わない）
    Lines(_) => SetApi
  }
}

///|
/// 返事から 1 歩を作る。api は送った口。1 つも変えていなければ None。
fn step_of_reply(api : Api, reply : Json) -> Step? {
  if api is FormatApi {
    return format_step_of_reply(reply)
  }
  if api is SortApi {
    // 位置の変わる行が無ければ undo は null で、戻す歩を積まない
    return match field(reply, "undo") {
      Some(Object(_) as u) =>
        @view.parse_sort_body(u).to_option().map(b => Sort(b))
      _ => None
    }
  }
  if api is FilterApi {
    // 条件も隠れも変わらない送り直しは、戻す歩を積まない
    guard field(reply, "sheet") is Some(String(sheet)) &&
      filter_undo_of_reply(reply) is Some(body) &&
      !(field(body, "filter") == field(reply, "filter") &&
      field(body, "rows") is Some(Array([]))) else {
      return None
    }
    return Some(Filter(sheet~, body~))
  }
  if api is (MoveApi | MoveBackApi) {
    // 元と同じ所への移動は何も変えず、undo は null
    return match field(reply, "undo") {
      Some(Object(_) as u) =>
        @view.parse_move_body(u).to_option().map(b => Move(b))
      _ => None
    }
  }
  write_step_of_reply(reply).map(w => Write(w))
}

///|
/// 値の書き込みの歩 write に、行を伸ばした返事（path に送った本文 body の返事 reply）の高さの歩を付ける。
/// 伸ばさなかった（手で決めた高さの行で skipped、変わらない）ときと、値の書き込みでない歩は write のまま。
/// layout は送ったときに知っていた番地の並びの版（隠すと大きさの歩と同じ。LineStep の layout）。
fn with_fit(
  write : Step,
  path : String,
  body : Json,
  reply : Json,
  layout~ : Int32,
) -> Step {
  match write {
    Write(w) =>
      match line_step_of_reply(path, body, reply, layout~) {
        Some(l) => Write({ ..w, fit: Some(l), })
        None => write
      }
    _ => write
  }
}

///|
/// fit を外した歩。値の書き込みでなければそのまま。
fn Step::without_fit(self : Step) -> Step {
  match self {
    Write(w) => Write({ ..w, fit: None, })
    _ => self
  }
}

///|
/// POST /api/format の返事の formatted から作る。読めない項目は飛ばさずに None（半端な 1 歩を積まない）。
fn format_step_of_reply(reply : Json) -> Step? {
  guard field(reply, "sheet") is Some(String(sheet)) &&
    field(reply, "formatted") is Some(Array(list)) else {
    return None
  }
  let restyled = []
  for f in list {
    guard field(f, "at") is Some(String(a)) &&
      @core.CellRef::parse(a) is Some(at) &&
      field(f, "style_before") is Some(Number(b, ..)) &&
      field(f, "style_after") is Some(Number(af, ..)) else {
      return None
    }
    restyled.push({ at, before: b.to_int(), after: af.to_int(), })
  }
  if restyled.is_empty() {
    None
  } else {
    Some(Format(sheet~, restyled~))
  }
}

///|
/// step を前に戻す要求の本文。書き込みは @view.revert_body、書式は restore。ほかで変わったセルはサーバーが戻さずに skipped で返す。
/// 元に戻した返事の step を渡すと、やり直しになる。
fn revert_request(step : Step) -> Json {
  match step {
    Write(w) =>
      @view.revert_body(w.sheet, w.written, version=Some(w.version)).to_json()
    Format(sheet~, restyled~) =>
      @view.FormatBody::Restore(
        sheet~,
        items=restyled.map(r => { at: r.at, style: r.before, expect: r.after, }),
        base=None,
      ).to_json()
    // base は移動の後の版のまま送る（並びが違えばサーバーが断る）
    Move(body) => body.to_json()
    Filter(body~, ..) => body
    // base は並べた後の版のまま送る（その後の番地のずれる編集をサーバーが断る）
    Sort(body) => body.to_json()
    Lines(_) => Json::null()
  }
}

///|
/// 移動の 1 歩が sheet に触れるか（元か先のシートか、restore で書くシート）。
fn @view.MoveBody::touches(self : @view.MoveBody, sheet : String) -> Bool {
  self.mv.from_sheet == sheet ||
  self.mv.to_sheet == sheet ||
  self.restore.iter().any(p => p.0 == sheet)
}

///|
/// 元に戻すとやり直すの列。
priv struct History {
  undo : Array[Step]
  redo : Array[Step]
}

///|
/// 新しく書いた。やり直しの列は消す（戻した後に書くと、古い後の中身へ飛ぶやり直しは意味を持たない）。
fn History::wrote(self : History, step : Step) -> Unit {
  self.undo.push(step)
  self.redo.clear()
}

///|
/// 元に戻すの列の歩 old（同じ値）を new に替える。無ければ（その間に捨てた）何もしない。
fn History::replace(self : History, old : Step, new : Step) -> Unit {
  for i, s in self.undo {
    if physical_equal(s, old) {
      self.undo[i] = new
      return
    }
  }
}

///|
/// 帯の「元に戻す」と「やり直す」を押せるか。列に歩があるか（押しても、並びが古くなった歩は pop_sendable が捨てる）。
fn history_buttons(h : History) -> (Bool, Bool) {
  (!h.undo.is_empty(), !h.redo.is_empty())
}

///|
/// 元に戻した返事の step を、やり直しの列に積む。
fn History::undone(self : History, step : Step) -> Unit {
  self.redo.push(step)
}

///|
/// やり直した返事の step を、元に戻すの列に積む（やり直しの列は残す）。
fn History::redone(self : History, step : Step) -> Unit {
  self.undo.push(step)
}

///|
/// 返事の skipped を、飛ばした理由（why）ごとにまとめた帯の文。飛ばしたセルが無ければ空。
fn skipped_text(reply : Json) -> String {
  guard field(reply, "skipped") is Some(Array(list)) else { return "" }
  // 理由ごとの番地。出す順は表の順
  let reasons : Array[(String, String)] = [
    ("changed", "ほかで変わったので、変えなかったセル: "),
    ("merged", "結合したセルの中なので、書かなかったセル: "),
    ("array", "配列数式の範囲なので、書かなかったセル: "),
  ]
  let parts : Array[String] = []
  for r in reasons {
    let ats = list.filter_map(s => {
      match (field(s, "why"), field(s, "at")) {
        // ほかで変わったセルは、今の中身も言う（何に変わったので戻さなかったかが分かる）
        (Some(String("changed")), Some(String(a))) if r.0 == "changed" =>
          Some(
            a +
            field(s, "now")
            .map(n => "（今は " + entry_text(n) + "）")
            .unwrap_or(""),
          )
        (Some(String(w)), Some(String(a))) if w == r.0 => Some(a)
        _ => None
      }
    })
    if !ats.is_empty() {
      parts.push(r.1 + cells_listed(ats))
    }
  }
  // 理由を知らない項目（invalid など）は、サーバーの message を添えて出す
  let others = list.filter_map(s => {
    match (field(s, "why"), field(s, "at")) {
      (Some(String(w)), Some(String(a))) if !reasons.iter().any(r => r.0 == w) =>
        Some(
          a + str(field(s, "message")).map(m => "（" + m + "）").unwrap_or(""),
        )
      (None, Some(String(a))) => Some(a)
      _ => None
    }
  })
  if !others.is_empty() {
    parts.push("書けなかったセル: " + others.join("、"))
  }
  parts.join("。")
}

///|
/// 断りの文に並べるセルの数。超えた分は「ほか N セル」にする（数千のセルの貼り付けで帯を埋めない）
const SKIPPED_SHOWN : Int32 = 3

///|
/// セルの並びを、先頭の SKIPPED_SHOWN 件と残りの件数の文にする。
fn cells_listed(ats : Array[String]) -> String {
  if ats.length() <= SKIPPED_SHOWN {
    return ats.join("、")
  }
  ats[:SKIPPED_SHOWN].join("、") +
  " ほか \{ats.length() - SKIPPED_SHOWN} セル"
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
    (None, Some((a, b))) => return col_letters(a) + ":" + col_letters(b)
    _ => ()
  }
  let one = (m.r0 == m.r1 && m.c0 == m.c1) || merges.iter().any(x => x == m)
  if one {
    address(m.r0, m.c0)
  } else {
    address(m.r0, m.c0) + ":" + address(m.r1, m.c1)
  }
}

///|
/// シート sheet の行か列の編集に合わせて、履歴をずらす。サーバーが編集でしたのと同じことを、戻す中身にもする。
/// - 書いた式の参照は、どのシートの 1 歩でも @formula.line_edit_rewrite で書き換える（ほかのシートの式も、編集したシートを指していればずれる）
/// - 編集したシートの 1 歩は、書いたセル（書式の 1 歩なら書式を変えたセル）の番地をずらす。消えた行か列のセルを含む 1 歩は、戻す先が無いので捨てる
///   （1 歩の一部だけを戻すと、まとめて書いたものが半端に戻る）
/// 返すのは、元に戻すとやり直すの列から捨てた歩の数（どちらも人が戻せなくなった操作なので足す）。
fn History::shift_lines(
  self : History,
  sheet : String,
  edit : @core.LineEdit,
) -> Int32 {
  let rewrite = @formula.line_edit_rewrite(sheet, edit)
  let entry = fn(home : String, e : @view.Entry) -> @view.Entry {
    match e {
      Formula(text) =>
        // 読めない式はサーバーも書き換えないので、そのまま残す
        match rewrite(text, home, 0, 0) {
          Some(t) => Formula(t)
          None => e
        }
      Value(_) => e
    }
  }
  // 編集したシートのセルの番地をずらす。消えた行か列なら None
  let shifted = fn(home : String, at : @core.CellRef) -> @core.CellRef? {
    if home == sheet {
      shift_cell(edit, at)
    } else {
      Some(at)
    }
  }
  let shift = fn(list : Array[Step]) -> Array[Step] {
    let out = []
    for step in list {
      match step {
        // 値と高さの歩の高さ（fit）は、行の番号をずらさずに残す。行の歩と同じく、送るときに pop_sendable が並びで決める
        Write({ sheet: home, written, .. } as ws) => {
          let moved = []
          for w in written {
            guard shifted(home, w.at) is Some(at) else { break }
            moved.push({
              ..w,
              at,
              before: entry(home, w.before),
              after: entry(home, w.after),
            })
          }
          if moved.length() == written.length() {
            out.push(Write({ ..ws, written: moved, }))
          }
        }
        Format(sheet=home, restyled~) => {
          let moved = []
          for r in restyled {
            guard shifted(home, r.at) is Some(at) else { break }
            moved.push({ ..r, at, })
          }
          if moved.length() == restyled.length() {
            out.push(Format(sheet=home, restyled=moved))
          }
        }
        // 版（base）を持つ移動と並べ替えの歩は、送るときに pop_sendable が並びで送れるかを決めるので、残す。
        // 版を持たない移動の歩（画面が作る revert_request）は、編集したシートに触れていれば捨てる（範囲と restore と
        // expect をずらし直す手間に見合わない）
        Move(body) =>
          if body.base is Some(_) || !body.touches(sheet) {
            out.push(step)
          }
        Filter(sheet=home, ..) => if home != sheet { out.push(step) }
        Sort(body) =>
          if body.base is Some(_) || body.sheet != sheet {
            out.push(step)
          }
        // 行と列の歩も、送るときに pop_sendable が並びで決める
        Lines(_) => out.push(step)
      }
    }
    out
  }
  let undo = shift(self.undo)
  let redo = shift(self.redo)
  let dropped = self.undo.length() -
    undo.length() +
    self.redo.length() -
    redo.length()
  self.undo.clear()
  self.undo.append(undo)
  self.redo.clear()
  self.redo.append(redo)
  dropped
}

///|
/// 行と列、移動、並べ替えの歩の、本文の番地の並びの版。サーバーは本文の base の並びが今と同じかを見て（stale_base）、
/// 違えば 409 で断る。版を持たない歩は None。
fn Step::rows_base(self : Step) -> Int32? {
  match self {
    Lines(l) => Some(l.layout)
    Sort(b) => b.base
    // 画面が作る移動の本文（revert_request）は base を持たない。shift_lines が編集したシートで捨てる
    Move(b) => b.base
    Write(_) | Format(..) | Filter(..) => None
  }
}

///|
/// 元に戻す（undo）かやり直す（redo）の列の先頭から、今の番地の並びで送れる歩を取り出す。
/// 並びの版（rows_base）を持つ歩は、それが same（最後に届いた番地のずれる event の same_rows）にあるか、
/// layout（その event の版）より後なら送れる。サーバーの stale_base と同じ決まり。送れない歩は捨て、その数も返す。
/// 値と高さの歩（Write の fit）は、高さだけが古ければ、高さを外した値の歩を返す。
/// WHY event で捨てない: 自分の編集の event では、下に積んだ歩の並びの版は same_rows に無い。上の歩を元に戻すと
/// 番地が戻り（same_rows に戻り）、送れるようになる。ほかの画面の編集も、そこで元に戻されれば送れるようになる
fn History::pop_sendable(
  self : History,
  undo : Bool,
  same~ : Array[Int32],
  layout~ : Int32,
) -> (Step?, Int32) {
  let list = if undo { self.undo } else { self.redo }
  let mut dropped = 0
  while list.pop() is Some(step) {
    // 値の歩に付けた高さの歩（fit）は、並びが古ければ高さだけを外して値の歩を送る（捨てた数には入れない）
    if step is Write({ fit: Some(l), .. }) &&
      l.layout < layout &&
      !same.contains(l.layout) {
      return (Some(step.without_fit()), dropped)
    }
    match step.rows_base() {
      Some(b) if b < layout && !same.contains(b) => dropped += 1
      _ => return (Some(step), dropped)
    }
  }
  (None, dropped)
}

///|
/// 行、列、範囲、シートが動いて、元に戻すの歩を捨てたときに帯に出す文。捨てていなければ None。
fn dropped_steps_text(dropped : Int32) -> String? {
  if dropped <= 0 {
    None
  } else {
    Some(
      "ほかで行、列、範囲かシートが動いたので、その前に行った \{dropped} 件の操作を元に戻せなくなった",
    )
  }
}

///|
/// 編集の軸の番号。
fn axis_of(edit : @core.LineEdit) -> @core.Axis {
  match edit {
    Insert(axis~, ..) | Delete(axis~, ..) => axis
  }
}

///|
/// 行か列の編集の後の、セルの番地。消えた行か列なら None。セルの挿入と削除（帯の編集）では、帯の外のセルは動かない。
fn shift_cell(edit : @core.LineEdit, at : @core.CellRef) -> @core.CellRef? {
  edit.cell(at)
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

///|
/// シートの足し、名前の変更、削除に合わせて、履歴を直す。サーバーが編集でしたのと同じことを、戻す中身にもする。
/// - 書いた式の参照は、どのシートの 1 歩でも @formula.sheet_edit_rewrite で書き換える（名前を変えたシートを指せば新しい名前、消したシートなら #REF!）
/// - 名前を変えたシートの 1 歩は、新しい名前のシートの 1 歩にする。消したシートの 1 歩は、戻す先が無いので捨てる
/// sheets は編集の前のシートの並び（3D 参照の端のシートを消したとき、端を寄せるのに使う）。
/// 返すのは、元に戻すとやり直すの列から捨てた歩の数。
fn History::apply_sheet_edit(
  self : History,
  edit : @core.SheetEdit,
  sheets~ : Array[String],
) -> Int32 {
  let rewrite = @formula.sheet_edit_rewrite(edit, sheets~)
  let entry = fn(home : String, e : @view.Entry) -> @view.Entry {
    match e {
      Formula(text) =>
        // 読めない式はサーバーも書き換えないので、そのまま残す
        match rewrite(text, home, 0, 0) {
          Some(t) => Formula(t)
          None => e
        }
      Value(_) => e
    }
  }
  // 編集の後のシートの名前。消したシートなら None
  let home_after = fn(home : String) -> String? {
    match edit {
      Add(..) => Some(home)
      Rename(from~, to~) => if home == from { Some(to) } else { Some(home) }
      Delete(name~) => if home == name { None } else { Some(home) }
    }
  }
  let fix = fn(list : Array[Step]) -> Array[Step] {
    list.filter_map(step => {
      match step {
        Write({ sheet: home, written, .. } as ws) =>
          home_after(home).map(sheet => {
            Write({
              ..ws,
              sheet,
              written: written.map(w => {
                ..w,
                before: entry(home, w.before),
                after: entry(home, w.after),
              }),
              fit: None,
            })
          })
        Format(sheet=home, restyled~) =>
          home_after(home).map(sheet => Format(sheet~, restyled~))
        // 移動の歩は、名前を変えたか消したシートに触れていれば捨てる（shift_lines と同じ）
        Move(body) =>
          match edit {
            Add(..) => Some(step)
            Rename(from=name, ..) | Delete(name~) =>
              if body.touches(name) {
                None
              } else {
                Some(step)
              }
          }
        Sort(body) =>
          home_after(body.sheet).map(sheet => Sort({ ..body, sheet, }))
        // 行と列の歩は、シートの編集で並びが変わり送れなくなる（シートの編集は逆を持たない）。削除の控えは
        // シートの名前でも照らすので名前を直して残せない
        Lines(_) => None
        Filter(sheet=home, body~) =>
          home_after(home).map(sheet => {
            guard body is Object(o) else { return Filter(sheet~, body~) }
            let o = o.copy()
            o["sheet"] = Json::string(sheet)
            Filter(sheet~, body=Json::object(o))
          })
      }
    })
  }
  let undo = fix(self.undo)
  let redo = fix(self.redo)
  let dropped = self.undo.length() -
    undo.length() +
    self.redo.length() -
    redo.length()
  self.undo.clear()
  self.undo.append(undo)
  self.redo.clear()
  self.redo.append(redo)
  dropped
}

///|
/// 行と列の削除の返事が戻せない削除（undo が null）なら、帯に出す文。理由はサーバーの返事の undo_blocked。
/// 戻せる削除と、削除でない返事は None。
fn delete_blocked(reply : Json) -> String? {
  guard field(reply, "undo") is Some(Null) &&
    field(reply, "edit")
    .bind(e => @view.parse_line_edit(e).to_option())
    .map(e => e is Delete(..))
    .unwrap_or(false) else {
    return None
  }
  Some(
    "この削除は元に戻せない" +
    str(field(reply, "undo_blocked")).map(w => "（\{w}）").unwrap_or(""),
  )
}

///|
/// 行と列の 1 歩を送った（undo なら元に戻した、でなければやり直した）後の歩。v は最後の返事の版、last は最後の返事。
/// 挿入と削除は、最後の返事の undo を逆向きの本文にする（削除の undo はサーバーの控えを指す deleted を持ち、
/// 前の本文の base を替えただけでは送れないため）。ほかは本文の base を v に替える。
/// やり直した削除が戻せない（delete_blocked）なら None で、歩を積まない。
fn next_line_step(
  l : LineStep,
  undo : Bool,
  v : Int32,
  last : Json,
) -> LineStep? {
  if delete_blocked(last) is Some(_) {
    return None
  }
  let re = (xs : Array[(String, Json)]) => {
    xs.map(p => (p.0, with_sheet_base(p.1, l.sheet, v)))
  }
  let back = reverse_of_reply(last).map(u => [u])
  let (u, r) = if undo {
    (re(l.undo), back.unwrap_or(re(l.redo)))
  } else {
    (back.unwrap_or(re(l.undo)), re(l.redo))
  }
  // 挿入と削除の本文は、戻した返事の版の並びで作り直す。隠すと大きさは並びを変えないので、元の並びのまま
  let layout = if back is Some(_) { v } else { l.layout }
  Some({ ..l, undo: u, redo: r, layout, })
}

///|
/// 削除を元に戻した返事の restored.skipped（削除の後にほかで変わったので書き戻さなかった部分）を伝える文。無ければ空。
fn restore_skipped_text(reply : Json) -> String {
  guard field(reply, "restored").bind(r => field(r, "skipped"))
    is Some(Array(list)) &&
    !list.is_empty() else {
    return ""
  }
  "削除を元に戻したが、削除の後にほかで変わった \{list.length()} か所（結合、規則、名前、式など）は書き戻さなかった"
}
