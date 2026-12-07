///|
/// 選んでいるセルと範囲。DOM に触れない。出来事（押す、広げる、送る、行と列の編集、つなぎ直し）ごとに、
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
/// (r, c) の 1 つのセルを選ぶ（押す、矢印、開いた直後）。結合の中なら結合の左上にする。
fn Selection::at(merges : Array[Merge], r : Int32, c : Int32) -> Selection {
  let p : @core.CellRef = match merge_at(merges, r, c) {
    Some(m) => { row: m.r0, col: m.c0, }
    None => { row: r, col: c, }
  }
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
/// 打つ先を残して、動く角を (r, c) にする（Shift と矢印、Shift を押しながら押す、ドラッグ）。
/// 範囲の中で打つ先を送った後なら、起点を打つ先に戻してから広げる（打つ先がいつも範囲の中にあるように）。
/// FIXME: Excel で打つ先を送った後に Shift と矢印を押したとき、どこを起点に広げるかを Microsoft の文書で確かめられていない
fn Selection::widen_to(self : Selection, r : Int32, c : Int32) -> Selection {
  {
    cursor: self.cursor,
    anchor: self.cursor,
    corner: { row: r, col: c, },
    tab_col: None,
  }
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
  self.widen_to(to.row, to.col)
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
  Selection::at(merges, to.row, to.col)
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
          Selection::at(merges, to.row, to.col)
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
    match axis_of(edit) {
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
