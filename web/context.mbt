///|
/// 右クリックのメニューの、DOM に触れない決まり。行か列の見出しなら行と列の操作（挿入、削除、隠す、表示する、高さと幅）、
/// セルなら並べ替えを出す。

///|
/// メニューを開いた先。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum MenuTarget {
  /// 行か列。at から count 本（0 から数える）
  Lines(axis~ : @core.Axis, at~ : Int32, count~ : Int32)
  /// セルの範囲
  Cells(Merge)
}

///|
/// 選んだ範囲 m が、axis の向きに行か列を丸ごと選んでいれば (最初, 最後)。n_cross は反対の向きの数（行なら列の数）。
fn whole_lines(
  m : Merge,
  axis : @core.Axis,
  n_cross : Int32,
) -> (Int32, Int32)? {
  match axis {
    Rows =>
      if m.c0 == 0 && m.c1 >= n_cross - 1 {
        Some((m.r0, m.r1))
      } else {
        None
      }
    Cols =>
      if m.r0 == 0 && m.r1 >= n_cross - 1 {
        Some((m.c0, m.c1))
      } else {
        None
      }
  }
}

///|
/// 見出しの i 番を右クリックした。丸ごと選んだ行か列に i が入っていればその全部、でなければ i だけ（i を選び直す）。
/// 返すのは (対象, 選び直すか)。
fn lines_target(
  m : Merge,
  axis : @core.Axis,
  i : Int32,
  n_cross : Int32,
) -> (MenuTarget, Bool) {
  match whole_lines(m, axis, n_cross) {
    Some((a, b)) if a <= i && i <= b =>
      (Lines(axis~, at=a, count=b - a + 1), false)
    _ => (Lines(axis~, at=i, count=1), true)
  }
}

///|
/// メニューの項目（動作の名前, 見出し）。
fn menu_items(t : MenuTarget) -> Array[(String, String)] {
  match t {
    Lines(axis~, count~, ..) => {
      let (line, where_, size) = match axis {
        Rows => ("行", "上", "行の高さ…")
        Cols => ("列", "左", "列の幅…")
      }
      let n = if count > 1 { " \{group_digits(count)} \{line}" } else { "" }
      [
        ("insert", "\{where_}に\{line}を挿入\{n}"),
        ("delete", "\{line}を削除\{n}"),
        ("hide", "\{line}を隠す"),
        ("show", "\{line}を表示する"),
        ("size", size),
      ]
    }
    Cells(_) =>
      [("sort-asc", "昇順に並べる"), ("sort-desc", "降順に並べる")]
  }
}

///|
/// セルの右クリックの並べ替えで並べる範囲。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum SortTarget {
  /// この範囲を並べる。header なら 1 行目を見出しとして並べない
  Fixed(@core.Range, header~ : Bool)
  /// 画面は全部のセルを持たないので、値の続く範囲と見出しの推しをサーバー（GET /api/region）に聞く
  Region
}

///|
/// 範囲を選んでいればその範囲（見出しなし）。1 行だけなら、オートフィルターの範囲の中ならその範囲（見出しあり）、
/// 外なら値の続く範囲（Excel と同じ）。
fn sort_target(m : Merge, filter : @core.Range?) -> SortTarget {
  if m.r0 < m.r1 {
    return Fixed(
      { start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
      header=false,
    )
  }
  match filter {
    Some(f) if f.start.row <= m.r0 &&
      m.r0 <= f.end.row &&
      f.start.col <= m.c0 &&
      m.c1 <= f.end.col => Fixed(f, header=true)
    _ => Region
  }
}
