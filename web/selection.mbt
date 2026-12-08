///|
/// 選んでいるセルと範囲。DOM に触れない。出来事（押す、広げる、送る、行と列の編集、形の取り直し、つなぎ直し）ごとに、
/// 前の Selection から次の Selection を作る純粋な関数を持つ。
/// 守る決まり: 打つ先（cursor）はいつも、起点（anchor）と動く角（corner）が作る範囲（range）の中にある。
/// どの関数もこの決まりを保った値を返す。

///|
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Selection {
  /// 打つ先。数式バーの中身と、番地の右のコメントの印はこのセル。押して選んだとき（at）は結合の左上。
  /// 行と列の編集とつなぎ直しの後は、結合の途中のセルになることがある（shift_lines、clamp）。
  cursor : @core.CellRef
  /// 範囲の起点の角。ふつうは打つ先と同じで、範囲の中で Enter と Tab で打つ先を送ると離れる。
  anchor : @core.CellRef
  /// 範囲の、起点と向かい合う動く角。範囲が 1 つのセルなら起点と同じ。
  corner : @core.CellRef
  /// Tab で打ち進めているときの、最初に Tab を押した列。次の Enter で、下の行のこの列へ戻る（Excel の動き）。
  /// Some になるのは、1 つのセルか 1 つの結合を選んで Tab で送った結果と、その後の Shift+Tab の結果だけ。ほかの出来事（Enter、Shift+Enter、
  /// 矢印、押す、広げる、範囲の中で送る）の結果は None。行と列の編集とつなぎ直しでは、打つ先と同じくずらす
  /// FIXME: Microsoft の文書で未確認（Keyboard shortcuts in Excel は Enter を「下のセルを選ぶ」とだけ書く）。Shift+Enter でも戻るかも未確認なので、忘れる。
  /// 縦に 2 行以上の結合から Enter したとき、結合の下の端の次の行へ行くかも未確認で、今は打つ先の行（結合の上の端）の次の行へ動く
  tab_col : Int32?
}

///|
/// セル at を選ぶ（押す、矢印、開いた直後）。結合の中なら結合の左上にする。
fn Selection::at(merges : Array[Merge], at : @core.CellRef) -> Selection {
  let p = merge_origin(merges, at)
  { cursor: p, anchor: p, corner: p, tab_col: None, }
}

///|
/// 範囲（両端を含む行と列）。結合に掛かれば結合の全体まで広げる。
fn Selection::range(self : Selection, merges : Array[Merge]) -> Merge {
  selection_range(
    merges,
    self.anchor.row,
    self.anchor.col,
    self.corner.row,
    self.corner.col,
  )
}

///|
/// 打つ先を残して、動く角を to にする（Shift と矢印、Shift を押しながら押す、ドラッグ）。
/// 範囲の中で打つ先を送った後なら、起点を打つ先に戻してから広げる（打つ先がいつも範囲の中にあるように）。
/// FIXME: Excel で打つ先を送った後に Shift と矢印を押したとき、どこを起点に広げるかを Microsoft の文書で確かめられていない
fn Selection::widen_to(self : Selection, to : @core.CellRef) -> Selection {
  { cursor: self.cursor, anchor: self.cursor, corner: to, tab_col: None, }
}

///|
/// Shift と矢印。動く角を (dr, dc) だけ動かして広げる。
fn Selection::widen_by(
  self : Selection,
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  dr : Int32,
  dc : Int32,
) -> Selection {
  let to = move_cell(rows, cols, merges, self.corner, dr, dc)
  self.widen_to(to)
}

///|
/// 矢印。打つ先を (dr, dc) だけ動かし、範囲は 1 つのセルに縮める。
fn Selection::move_by(
  self : Selection,
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  dr : Int32,
  dc : Int32,
) -> Selection {
  let to = move_cell(rows, cols, merges, self.cursor, dr, dc)
  Selection::at(merges, to)
}

///|
/// Enter と Tab。範囲を選んでいれば、範囲を残して打つ先だけを範囲の中で送る（next_in_range）。
/// 1 つのセルか 1 つの結合なら move_by と同じ。
fn Selection::advance(
  self : Selection,
  rows : Axis,
  cols : Axis,
  merges : Array[Merge],
  dr : Int32,
  dc : Int32,
) -> Selection {
  if dr == 0 && dc == 0 {
    return self
  }
  match
    next_in_range(rows, cols, merges, self.range(merges), self.cursor, dr, dc) {
    Some(p) => { ..self, cursor: p, tab_col: None, }
    None =>
      match (dr, dc, self.tab_col) {
        // Tab: 最初の Tab の列を覚え、続く Tab と Shift+Tab では変えない。覚えていない Shift+Tab は覚えない
        (0, 1, _) | (0, -1, Some(_)) => {
          let next = self.move_by(rows, cols, merges, dr, dc)
          { ..next, tab_col: Some(self.tab_col.unwrap_or(self.cursor.col)), }
        }
        // Enter: 覚えた列の今の行のセルから、Enter と同じく下へ（非表示の行と結合を飛ばす）
        (1, 0, Some(c)) => {
          let to = move_cell(
            rows,
            cols,
            merges,
            { row: self.cursor.row, col: c, },
            1,
            0,
          )
          Selection::at(merges, to)
        }
        _ => self.move_by(rows, cols, merges, dr, dc)
      }
  }
}

///|
/// 開いているシートの行か列の編集の後。3 つの点を、編集の軸の番号だけずらす（shift_selected）。count は編集の後の行か列の数。
/// 消えた行か列にあった点は、消した所のすぐ後に来たものへ寄せる。3 つを同じ規則でずらすので、打つ先は範囲の中に残る。
fn Selection::shift_lines(
  self : Selection,
  edit : @core.LineEdit,
  count : Int32,
) -> Selection {
  let shift = fn(p : @core.CellRef) -> @core.CellRef {
    match edit.axis() {
      Rows => { row: shift_selected(edit, p.row, count), col: p.col, }
      Cols => { row: p.row, col: shift_selected(edit, p.col, count), }
    }
  }
  {
    cursor: shift(self.cursor),
    anchor: shift(self.anchor),
    corner: shift(self.corner),
    tab_col: self.tab_col.map(c => shift({ row: self.cursor.row, col: c, }).col),
  }
}

///|
/// 開いているシートのセルの挿入か削除（帯の編集）の後。3 つの点を、点のセルが動いた先へずらす（LineEdit::cell）。
/// 帯の外の点は動かない。消えたセルにあった点は、その番地に残す（消した所に詰めて来たセルを指す）。
/// 打っている間に別の書き手が帯の編集をしても、打ち先のセルについていく。
fn Selection::shift_cells(self : Selection, edit : @core.LineEdit) -> Selection {
  let shift = fn(p : @core.CellRef) { edit.cell(p).unwrap_or(p) }
  {
    cursor: shift(self.cursor),
    anchor: shift(self.anchor),
    corner: shift(self.corner),
    tab_col: self.tab_col,
  }
}

///|
/// サーバーを起動し直した後（つなぎ直し）。保存していない編集は消え、どこへずれたかは分からないので、番地はそのままにして
/// rows 行と cols 列のシートの中へ収める。3 つを同じく端へ寄せるので、打つ先は範囲の中に残る。
fn Selection::clamp(self : Selection, rows : Int32, cols : Int32) -> Selection {
  let fit = fn(p : @core.CellRef) -> @core.CellRef {
    {
      row: @cmp.maximum(0, @cmp.minimum(p.row, rows - 1)),
      col: @cmp.maximum(0, @cmp.minimum(p.col, cols - 1)),
    }
  }
  {
    cursor: fit(self.cursor),
    anchor: fit(self.anchor),
    corner: fit(self.corner),
    tab_col: self.tab_col.map(c => fit({ row: self.cursor.row, col: c, }).col),
  }
}

///|
/// 格子が覆わなければならない一番遠いセル（形を取り直すときに SheetView::from_json の reach に足す）。
/// 格子の行と列の数は (rows, cols)。打つ先はいつも覆う（打っている文字の書き先を動かさない）。丸ごと選んだ行（列）の
/// 範囲の角は、列（行）の向きには求めない。格子の端に付いていく（reshaped）ので、求めると取り直すたびに格子が伸びる。
fn Selection::needs(
  self : Selection,
  merges : Array[Merge],
  rows : Int32,
  cols : Int32,
) -> @core.CellRef {
  let (whole_rows, whole_cols) = self.whole(merges, rows, cols)
  let far = fn(a : Int32, b : Int32) { @cmp.maximum(a, b) }
  {
    row: if whole_cols {
      self.cursor.row
    } else {
      far(far(self.anchor.row, self.corner.row), self.cursor.row)
    },
    col: if whole_rows {
      self.cursor.col
    } else {
      far(far(self.anchor.col, self.corner.col), self.cursor.col)
    },
  }
}

///|
/// 範囲が行を丸ごと（列の端から端まで）と、列を丸ごと（行の端から端まで）選んでいるか。
/// 結合で広げた範囲で決める（番地の欄の 3:5 と同じ whole_lines）。
fn Selection::whole(
  self : Selection,
  merges : Array[Merge],
  rows : Int32,
  cols : Int32,
) -> (Bool, Bool) {
  let m = self.range(merges)
  (whole_lines(m, Rows, cols) is Some(_), whole_lines(m, Cols, rows) is Some(_))
}

///|
/// 格子の行と列の数が (rows, cols) から (new_rows, new_cols) に変わった（形を取り直した）。merges は取り直す前の結合。
/// 丸ごと選んだ行（列）は、新しい格子の端までを選んだままにする（古い端にある点を新しい端へ動かす。打つ先も同じ）。
/// ほかは番地を残し、格子の外に出たものだけを端へ寄せる（格子は needs のセルまで覆うので、ふつうは寄せない）。
/// 選択が格子の外を指すと、描くときに Axis::start が外を読む。
fn Selection::reshaped(
  self : Selection,
  merges : Array[Merge],
  rows : Int32,
  cols : Int32,
  new_rows : Int32,
  new_cols : Int32,
) -> Selection {
  let (whole_rows, whole_cols) = self.whole(merges, rows, cols)
  let follow = fn(p : @core.CellRef) -> @core.CellRef {
    {
      row: if whole_cols && p.row >= rows - 1 {
        new_rows - 1
      } else {
        p.row
      },
      col: if whole_rows && p.col >= cols - 1 {
        new_cols - 1
      } else {
        p.col
      },
    }
  }
  {
    ..self,
    cursor: follow(self.cursor),
    anchor: follow(self.anchor),
    corner: follow(self.corner),
  }.clamp(new_rows, new_cols)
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
