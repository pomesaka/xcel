///|
/// 右クリックのメニューの、DOM に触れない決まり。行か列の見出しなら行と列の操作（挿入、削除、隠す、表示する、高さと幅、中身に合わせる）、
/// セルなら切り取りから書式までを出す。

///|
/// メニューを開いた先。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum MenuTarget {
  /// 行か列。at から count 本（0 から数える）
  Lines(axis~ : @core.Axis, at~ : Int32, count~ : Int32)
  /// セルの範囲
  Cells(Merge)
  /// セルのメニューの「挿入…」の 2 段目。範囲にセルを足して右か下へずらすか、行か列を丸ごと挿入するかを選ぶ
  InsertLines(Merge)
  /// セルのメニューの「削除…」の 2 段目。範囲のセルを消して左か上へ詰めるか、行か列を丸ごと消すかを選ぶ
  DeleteLines(Merge)
}

///|
/// メニューの 1 項目。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct MenuItem {
  /// 押したときの動作の名前（on_menu_item が読む）
  act : String
  label : String
  /// 同じ動きのキー。初めて触る人がメニューからキーを覚えられるよう、右に出す。無ければ空
  key : String
  /// 消す操作。危ない操作の色で出す
  danger : Bool
  /// 前に区切り線を引く
  sep : Bool
}

///|
fn menu_item(
  act : String,
  label : String,
  key~ : String = "",
  danger~ : Bool = false,
  sep~ : Bool = false,
) -> MenuItem {
  { act, label, key, danger, sep, }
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
/// メニューの項目。can_format が偽（styles.xml の無いブック）なら「セルの書式…」を出さない。
/// freeze は今の固定で、行と列のメニューに「固定を外す」を出すかを決める。
fn menu_items(
  t : MenuTarget,
  can_format~ : Bool = true,
  freeze~ : @core.Freeze? = None,
) -> Array[MenuItem] {
  match t {
    Lines(axis~, count~, ..) => {
      let (line, _, size) = line_words(axis)
      let items = [
        insert_item("insert", axis, count),
        delete_item("delete", axis, count),
        menu_item("hide", "\{line}を隠す"),
        menu_item("show", "\{line}を表示する"),
        menu_item("size", size),
      ]
      // 境のダブルクリックと同じ（境のダブルクリックを知らなくても、ここで見つけられるようにする）
      items.push(
        menu_item(
          "fit",
          if axis is Cols {
            "幅を中身に合わせる"
          } else {
            "高さを中身に合わせる"
          },
        ),
      )
      items.push(menu_item("freeze", "ここまで\{line}を固定", sep=true))
      if freeze is Some(_) {
        items.push(menu_item("unfreeze", "固定を外す"))
      }
      items
    }
    // FIXME: 並びを Microsoft の文書で確かめる。セルのメニューの並びを書いた support と learn の頁が見つからず、
    // Excel for Windows の並び（切り取り、コピー、貼り付け、挿入、削除、内容のクリア、並べ替え、コメント、セルの書式）に合わせた
    Cells(_) => {
      let items = [
        menu_item("cut", "切り取り", key="⌘X"),
        menu_item("copy", "コピー", key="⌘C"),
        menu_item("paste", "貼り付け", key="⌘V"),
        menu_item("insert", "挿入…", sep=true),
        menu_item("delete", "削除…"),
        menu_item("clear", "内容のクリア", key="Delete"),
        menu_item("sort-asc", "昇順に並べる", sep=true),
        menu_item("sort-desc", "降順に並べる"),
        menu_item("comment", "コメントを書く", sep=true, key="⌘⌥M"),
      ]
      if can_format {
        items.push(menu_item("format", "セルの書式…", sep=true))
      }
      items
    }
    // Excel の「セルの挿入」「削除」の並び（右か左、下か上、行全体、列全体）に合わせた。act はセルをずらす向きの
    // 名前（@view.shift_name）か rows、cols で、second_step が読む
    InsertLines(m) =>
      [
        menu_item("right", "セルを右へずらす"),
        menu_item("down", "セルを下へずらす"),
        { ..insert_item("rows", Rows, span(m, Rows).1), sep: true, },
        insert_item("cols", Cols, span(m, Cols).1),
      ]
    DeleteLines(m) =>
      [
        menu_item("left", "セルを左へ詰める", danger=true),
        menu_item("up", "セルを上へ詰める", danger=true),
        { ..delete_item("rows", Rows, span(m, Rows).1), sep: true, },
        delete_item("cols", Cols, span(m, Cols).1),
      ]
  }
}

///|
/// count 本の行（列）を上（左）に挿入する項目。
fn insert_item(act : String, axis : @core.Axis, count : Int32) -> MenuItem {
  let (line, where_, _) = line_words(axis)
  menu_item(act, "\{where_}に\{line}を挿入\{line_count(count, line)}")
}

///|
/// count 本の行（列）を消す項目。
fn delete_item(act : String, axis : @core.Axis, count : Int32) -> MenuItem {
  let (line, _, _) = line_words(axis)
  menu_item(act, "\{line}を削除\{line_count(count, line)}", danger=true)
}

///|
/// 見出しのメニューの「ここまで行を固定」「ここまで列を固定」で送る固定。last は押した（選んだ）行か列の最後で、
/// その行か列までを固定する。もう片方の向きは今の固定（current）のまま。
fn freeze_upto(
  axis : @core.Axis,
  last : Int32,
  current : @core.Freeze?,
) -> @core.Freeze {
  let (rows, cols) = match current {
    Some(f) => (f.rows, f.cols)
    None => (0, 0)
  }
  match axis {
    Rows => { rows: last + 1, cols, }
    Cols => { rows, cols: last + 1, }
  }
}

///|
/// 向きの言葉（行か列、挿入する側、大きさの項目）。
fn line_words(axis : @core.Axis) -> (String, String, String) {
  match axis {
    Rows => ("行", "上", "行の高さ…")
    Cols => ("列", "左", "列の幅…")
  }
}

///|
/// 2 本以上なら「 3 行」。1 本なら数を出さない。
fn line_count(count : Int32, line : String) -> String {
  if count > 1 {
    " \{group_digits(count)} \{line}"
  } else {
    ""
  }
}

///|
/// 範囲 m が axis の向きに掛かる (最初, 本数)。
fn span(m : Merge, axis : @core.Axis) -> (Int32, Int32) {
  match axis {
    Rows => (m.r0, m.r1 - m.r0 + 1)
    Cols => (m.c0, m.c1 - m.c0 + 1)
  }
}

///|
/// 2 段目で選んだ動作。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum SecondStep {
  /// 行か列を丸ごと挿入か削除する（/api/rows/*、/api/cols/*）
  WholeLines(axis~ : @core.Axis, at~ : Int32, count~ : Int32)
  /// 範囲のセルを足すか消し、帯のセルをずらす（/api/cells/*）
  ShiftCells(@core.Range, @core.CellShift)
}

///|
/// 2 段目（InsertLines か DeleteLines）の項目 act を、選んだ範囲 m に当てる動作にする。op は挿入の 2 段目か削除の 2 段目か。
/// act が "rows" か "cols" なら行か列を丸ごと、挿入なら "right" か "down"、削除なら "left" か "up" でセルをずらす。
/// ほかの act なら None。
fn second_step(m : Merge, act : String, op : @view.LineOp) -> SecondStep? {
  let axis : @core.Axis = match act {
    "rows" => Rows
    "cols" => Cols
    _ => {
      let shift = @view.parse_shift(act, op).to_option()
      return shift.map(s => {
        ShiftCells(
          { start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
          s,
        )
      })
    }
  }
  let (at, count) = span(m, axis)
  Some(WholeLines(axis~, at~, count~))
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
