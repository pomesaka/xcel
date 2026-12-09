///|
/// ほかの書き手（CLI か、ほかの画面）が変えたセルを知らせる（xwb の flash と同じ考え方）。版を上げる event の data の client
/// （サーバーの change_event が付ける）が自分の client でなければ、変えた範囲を格子の上で flash_ms だけ光らせる。
/// 変えた範囲が今のシートの見えている所に無ければ、格子は動かさず（人の作業を邪魔しない）、帯の知らせ（#notice）に積む。
/// 知らせは時間で消さず、人が移るか閉じるまで残す。積もったら件数でまとめ、押すとエージェントの変更の一覧
/// （agent_ui.mbt）を開く。自分の操作は光らせない。
/// 見えているかは、光の枠を描く draw_flashes が、描くのと同じ flash_rect で決める（固定した行と列の下に隠れる所と、
/// 格子の上に浮く札（知らせ、狭い幅の断り）と重なる行も見えていないとみなす。flash_seen）。event を受けた時点では決めず、次の描画で決める。

///|
/// 光らせる長さ（ミリ秒）。xwb の .el.flash と同じ。
let flash_ms : Double = 1800.0

///|
/// 光を濃いまま保つ長さ（ミリ秒）。その後 flash_ms までに薄れて消える。
/// WHY 保つ: 初めから薄れると、目を向けたときにはもう見分けにくい
let flash_hold_ms : Double = 1200.0

///|
/// 1 つの event で光らせる範囲の数の上限。超えたら、全部を囲む 1 つの範囲にまとめる（CLI が数千のセルを書いても、
/// 描画のたびに範囲ごとに描かない）。
let flash_range_limit = 64

///|
/// ほかの書き手が変えた所。
priv struct Changed {
  sheet : String
  /// 変えた範囲。行か列の丸ごとは、反対の向きの全部の範囲。無い（シートの編集、規則）なら空
  ranges : Array[@core.Range]
  /// 帯の文の、出来事を言う部分
  phrase : Phrase
  /// 押して移れるか。消したシートには移れない
  reachable : Bool
}

///|
/// 帯の文の、出来事を言う部分。場所とシートの名前をどこまで含むかで分ける。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Phrase {
  /// 範囲の綴りの後ろに続く（助詞から。「に書いた」「の書式を変えた」）
  After(String)
  /// 場所を含むが、シートの名前は含まない（「5行目に1行を挿入した」）
  Placed(String)
  /// シートの名前まで含む（「シート S を足した」）
  Named(String)
}

///|
/// 光っている範囲。
priv struct Flash {
  sheet : String
  ranges : Array[@core.Range]
  /// 光り始めた時刻（now）
  from : Double
  /// 見えているかをまだ決めていなければ、見えていないときに帯に積む知らせ
  mut pending : Notice?
}

///|
/// event の client（書き手の名乗り）の書き手。自分なら None。名乗りが空なら CLI（サーバーの Writer::of_header と同じ決め）。
fn author_of(client : String, own : String) -> Author? {
  if client == own {
    None
  } else if client == "" {
    Some(Cli)
  } else {
    Some(OtherScreen)
  }
}

///|
/// 行か列の at から count 本の丸ごとの範囲。across（セルの挿入と削除のずらした帯）があれば、反対の向きをそこに限る。
fn line_range(
  axis : @core.Axis,
  at : Int32,
  count : Int32,
  across : (Int32, Int32)?,
) -> @core.Range {
  let last = at + @cmp.maximum(count, 1) - 1
  match axis {
    Rows => {
      let (c0, c1) = across.unwrap_or((0, @core.MAX_COLS - 1))
      { start: { row: at, col: c0, }, end: { row: last, col: c1, }, }
    }
    Cols => {
      let (r0, r1) = across.unwrap_or((0, @core.MAX_ROWS - 1))
      { start: { row: r0, col: at, }, end: { row: r1, col: last, }, }
    }
  }
}

///|
fn axis_field(j : Json) -> @core.Axis? {
  str(field(j, "axis")).bind(@view.axis_of_name)
}

///|
fn range_at(j : Json?) -> Array[@core.Range] {
  match str(j).bind(s => @core.Range::parse(s)) {
    Some(r) => [r]
    None => []
  }
}

///|
/// 版を上げる event（種類 kind と data の j）から、変えた所。読めなければ None。
/// どの種類も、event の data（返事と同じ形）だけから決める。
fn changed_of_event(kind : @view.ChangeKind, j : Json) -> Changed? {
  guard str(field(j, "sheet")) is Some(sheet) else { return None }
  let items = (key : String) => {
    match field(j, key) {
      Some(Array(list)) => list
      _ => []
    }
  }
  // 大きさと隠れの before は、書いた行か列を同じ値ごとにまとめた並び。extra は後ろに足す本数
  let lines_of_before = (extra : Int32) => {
    guard axis_field(j) is Some(axis) else { return [] }
    items("before").filter_map(b => {
      match (field(b, "at"), field(b, "count")) {
        (Some(Number(a, ..)), Some(Number(n, ..))) =>
          Some(line_range(axis, a.to_int(), n.to_int() + extra, None))
        _ => None
      }
    })
  }
  let (ranges, phrase) = match kind {
    CellValues =>
      (
        items("written").filter_map(w => {
          str(field(w, "at"))
          .bind(a => @core.CellRef::parse(a))
          .map(at => @core.Range::{ start: at, end: at, })
        }),
        After("に書いた"),
      )
    Format => (range_at(field(j, "range")), After("の書式を変えた"))
    // 直しはいくつかのシートにまたがる。data の sheet（返事の最初のシート）のセルだけを光らせる
    Fix =>
      (
        items("fixed").filter_map(w => {
          guard str(field(w, "sheet")) == Some(sheet) else { return None }
          str(field(w, "at"))
          .bind(a => @core.CellRef::parse(a))
          .map(at => @core.Range::{ start: at, end: at, })
        }),
        After("を直した"),
      )
    Merge => {
      let merged = range_at(field(j, "merged"))
      let removed = items("removed")
        .iter()
        .flat_map(r => range_at(Some(r)).iter())
        .collect()
      (merged + removed, After("の結合を変えた"))
    }
    Size => (lines_of_before(0), After("の大きさを変えた"))
    // 隠した行か列は高さか幅が 0 で光らないので、すぐ後ろの 1 本も含めて、隠した所の境を光らせる
    Hidden => (lines_of_before(1), After("の表示と非表示を変えた"))
    AutoFilter =>
      (
        range_at(field(j, "filter").bind(f => field(f, "range"))),
        After("のフィルターを変えた"),
      )
    Lines => {
      guard field(j, "edit") is Some(e) && @view.parse_line_edit(e) is Ok(edit) else {
        return None
      }
      let (axis, at, count, across, insert) = match edit {
        Insert(axis~, at~, count~, across~) => (axis, at, count, across, true)
        Delete(axis~, at~, count~, across~) => (axis, at, count, across, false)
      }
      let band = match across {
        Band(first~, last~) => Some((first, last))
        Whole => None
      }
      // 消したときは、詰めた後の最初の行か列（消した所の境）を光らせる
      let ranges = [line_range(axis, at, if insert { count } else { 1 }, band)]
      let did = if insert { "挿入した" } else { "削除した" }
      match band {
        // セルの帯は、範囲の綴りで場所を書く（「B3:C4 にセルを挿入した」）
        Some(_) =>
          (
            ranges,
            After(
              if insert {
                "にセルを挿入した"
              } else {
                "でセルを削除した"
              },
            ),
          )
        // 行か列の丸ごとは「5行目に2行を挿入した」「C列から1列を削除した」
        None => {
          let (place, unit) = match axis {
            Rows => ("\{at + 1}行目", "行")
            Cols => (@core.col_to_letters(at) + "列", "列")
          }
          let particle = if insert { "に" } else { "から" }
          (ranges, Placed("\{place}\{particle}\{count}\{unit}を\{did}"))
        }
      }
    }
    // 空になった元の範囲でなく、中身の行き先を光らせる（人が追いたいのは中身）
    Move => {
      let to_sheet = str(field(j, "to_sheet")).unwrap_or(sheet)
      return Some({
        sheet: to_sheet,
        ranges: range_at(field(j, "to")),
        phrase: After("へ動かした"),
        reachable: true,
      })
    }
    Sort => (range_at(field(j, "range")), After("を並べ替えた"))
    Rules => ([], After("の条件付き書式か入力規則を変えた"))
    // シートの足す、名前の変更、消すを分けて書く。シートの名前は文の中に書く
    Sheets => {
      let from = str(field(j, "from")).unwrap_or(sheet)
      let (verb, reachable) = match str(field(j, "op")) {
        Some("add") => ("シート \{sheet} を足した", true)
        Some("rename") =>
          ("シート \{from} の名前を \{sheet} に変えた", true)
        Some("delete") => ("シート \{sheet} を消した", false)
        _ => return None
      }
      return Some({ sheet, ranges: [], phrase: Named(verb), reachable, })
    }
  }
  Some({ sheet, ranges, phrase, reachable: true, })
}

///|
/// 範囲の綴り。行か列の丸ごとは「3〜5行目」「C〜D列」にする（lines_text）。
fn range_text(r : @core.Range) -> String {
  match full_lines(r) {
    Some((axis, a, b)) => lines_text(axis, a, b)
    None => r.to_a1()
  }
}

///|
/// 行か列の丸ごとの範囲なら（向き, 最初, 最後）。番号は 0 から。
fn full_lines(r : @core.Range) -> (@core.Axis, Int32, Int32)? {
  if r.start.col == 0 && r.end.col == @core.MAX_COLS - 1 {
    Some((Rows, r.start.row, r.end.row))
  } else if r.start.row == 0 && r.end.row == @core.MAX_ROWS - 1 {
    Some((Cols, r.start.col, r.end.col))
  } else {
    None
  }
}

///|
/// 行か列の丸ごとの綴り。「250行目」「250〜251行目」「C列」「C〜D列」。帯の知らせ、移るボタン、エージェントの変更の一覧の行が
/// 同じ書き方になるよう、どれもここを通す。番号は 0 から。
fn lines_text(axis : @core.Axis, a : Int32, b : Int32) -> String {
  let name = (i : Int32) => {
    match axis {
      Rows => (i + 1).to_string()
      Cols => @core.col_to_letters(i)
    }
  }
  let unit = match axis {
    Rows => "行目"
    Cols => "列"
  }
  if a == b {
    name(a) + unit
  } else {
    "\{name(a)}〜\{name(b)}\{unit}"
  }
}

///|
/// 帯の知らせの文。current は今のシートの名前で、今のシートなら「S!」を省く。範囲が無ければシートを、2 つ以上なら
/// 最初の範囲と件数を書く。
fn notice_text(author : Author, c : Changed, current : String) -> String {
  let here = c.sheet == current
  let body = match (c.phrase, c.ranges) {
    (Named(t), _) => t
    (Placed(t), _) if here => t
    (Placed(t), _) => "シート \{c.sheet} の\{t}"
    (After(t), []) if here => "このシート" + t
    (After(t), []) => "シート \{c.sheet} " + t
    (After(t), [r, ..] as rs) => {
      let sheet = if here { "" } else { c.sheet + "!" }
      let at = sheet + range_text(r)
      // 「行目」「列」で終わる綴りは日本語に続くので、助詞の前に空白を入れない
      let space = if full_lines(r) is Some(_) { "" } else { " " }
      if rs.length() > 1 {
        "\{at} など\{rs.length()}か所\{t}"
      } else {
        "\{at}\{space}\{t}"
      }
    }
  }
  "\{author.label()} \{body}"
}

///|
/// 光らせる範囲。flash_range_limit を超えたら、全部を囲む 1 つの範囲にまとめる。
fn flash_ranges(ranges : Array[@core.Range]) -> Array[@core.Range] {
  guard ranges.length() > flash_range_limit else { return ranges }
  let first = ranges[0]
  let mut r0 = first.start.row
  let mut c0 = first.start.col
  let mut r1 = first.end.row
  let mut c1 = first.end.col
  for r in ranges {
    r0 = @cmp.minimum(r0, r.start.row)
    c0 = @cmp.minimum(c0, r.start.col)
    r1 = @cmp.maximum(r1, r.end.row)
    c1 = @cmp.maximum(c1, r.end.col)
  }
  [{ start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, }]
}

///|
/// 範囲 r の光の枠を描く長方形 (x0, y0, x1, y1) と、切り抜く左上 (cx, cy)。スクロールの位置 (sx, sy) と canvas の大きさ
/// (vw, vh) で、見えている所（固定した行と列の下を除く）に少しも掛からなければ None。描画（draw_flashes）と、帯に
/// 知らせるかの判定（flash_seen）が、どちらもこれを通す。
fn flash_rect(
  sv : SheetView,
  r : @core.Range,
  sx : Double,
  sy : Double,
  vw : Double,
  vh : Double,
) -> ((Double, Double, Double, Double), (Double, Double))? {
  let c1 = @cmp.minimum(r.end.col + 1, sv.cols.count())
  let r1 = @cmp.minimum(r.end.row + 1, sv.rows.count())
  guard r.start.col < c1 && r.start.row < r1 else { return None }
  let x0 = col_x(sv, r.start.col, sx)
  let y0 = row_y(sv, r.start.row, sy)
  // 右と下の端は、最後の列と行の側のスクロールで決める（固定した所の中の範囲は、固定の外の端でスクロールしない）
  let x1 = col_x(sv, c1 - 1, sx) + sv.cols.start(c1) - sv.cols.start(c1 - 1)
  let y1 = row_y(sv, r1 - 1, sy) + sv.rows.start(r1) - sv.rows.start(r1 - 1)
  let (cx, cy) = clip_origin(sv, r.start.row, r.start.col)
  // 見えるのは、切り抜きの左上から canvas の端までと、枠の長方形の重なり
  let (vx0, vy0) = (@cmp.maximum(x0, cx), @cmp.maximum(y0, cy))
  let (vx1, vy1) = (@cmp.minimum(x1, vw), @cmp.minimum(y1, vh))
  guard vx0 < vx1 && vy0 < vy1 else { return None }
  Some(((x0, y0, x1, y1), (cx, cy)))
}

///|
/// 光らせる範囲のどれかが、今の格子で見えているか。covers は格子の上に浮く札（知らせと、狭い幅の断り）が覆う
/// 縦の区間 (上, 下)（canvas の座標）で、札と重なる行は、一部でも覆われていれば見えていないとみなす（光っても札の下に隠れ、
/// 知らせを出す理由の「見えない所の変更」に当たる）。
fn flash_seen(
  sv : SheetView,
  sheet : String,
  ranges : Array[@core.Range],
  sx : Double,
  sy : Double,
  vw : Double,
  vh : Double,
  covers : Array[(Double, Double)],
) -> Bool {
  let rows = covers.map(c => cover_rows(sv, sy, c))
  sheet == sv.name &&
  ranges
  .iter()
  .any(r => {
    guard flash_rect(sv, r, sx, sy, vw, vh) is Some(((_, y0, _, y1), (_, cy))) else {
      return false
    }
    span_left(@cmp.maximum(y0, cy), @cmp.minimum(y1, vh), rows)
  })
}

///|
/// 札が覆う縦の区間 cover を、重なる行の上端と下端まで広げる。sy は縦のスクロール。
fn cover_rows(
  sv : SheetView,
  sy : Double,
  cover : (Double, Double),
) -> (Double, Double) {
  let frozen_h = sv.rows.start(sv.freeze_rows)
  // canvas の y の所の行。固定した行の帯の中なら、スクロールしない位置で引く
  let row_at = (y : Double) => {
    let pos = y - gutter_h
    if pos < frozen_h {
      sv.rows.index_at(pos)
    } else {
      sv.rows.index_at(pos + sy)
    }
  }
  let top = row_y(sv, row_at(cover.0), sy)
  let last = row_at(cover.1)
  let bottom = row_y(sv, last, sy) + sv.rows.size(last)
  (@cmp.minimum(top, cover.0), @cmp.maximum(bottom, cover.1))
}

///|
/// 縦の区間 [top, bottom) に、covers のどれにも覆われない所が残るか。
fn span_left(
  top : Double,
  bottom : Double,
  covers : Array[(Double, Double)],
) -> Bool {
  let sorted = covers.copy()
  sorted.sort_by((a, b) => a.0.compare(b.0))
  let mut at = top
  for c in sorted {
    if c.0 > at {
      break
    }
    at = @cmp.maximum(at, c.1)
  }
  at < bottom
}

///|
/// 帯に積んだ知らせの 1 件。
/// 文は持たず、描くたびに今のシートで作る（積んだ後にシートを移っても、どのシートの話かを読めるように）。
priv struct Notice {
  author : Author
  changed : Changed
  /// エージェントの変更の一覧（サーバーの記録）に載る種類の変更か。CLI のセルの中身の変更、行と列とセルの削除、
  /// 移動、並べ替えだけが載る（書式、大きさ、隠れ、結合、フィルター、規則、シートの編集は記録に入らない）
  listed : Bool
}

///|
/// エージェントの変更の記録（cmd/xcel-serve の ChangeLog）に入る event の種類。直し（Fix）は値の直しのあるときだけ入る
/// （fixes_values）。
let listed_kinds : Array[@view.ChangeKind] = [CellValues, Lines, Move, Sort]

///|
/// 知らせから移る先。最初の範囲で、無ければシートを開くだけ。
fn Notice::at(self : Notice) -> @core.Range? {
  self.changed.ranges.get(0)
}

///|
/// 帯の知らせのボタンを押したときの行き先。
priv enum NoticeGo {
  /// シートの範囲（None ならシートを開くだけ）へ移る
  Move(String, @core.Range?)
  /// エージェントの変更の一覧を開く
  OpenList
}

///|
/// 帯の知らせの（文, ボタンの文と行き先）。知らせが無ければ None。current は今のシートの名前。
/// 1 件なら出来事の文と移る先を、2 件からは回数でまとめる。まとめた中に一覧に載る CLI の変更があれば、押すと
/// エージェントの変更の一覧を開く。無ければ（ほかの画面の変更か、CLI の書式や大きさの変更だけなら）、最後の所へ移る。
fn notice_view(
  list : Array[Notice],
  current : String,
) -> (String, (String, NoticeGo)?)? {
  guard list.last() is Some(last) else { return None }
  // ボタンの文にシートの名前を入れない（長い名前でボタンが縮まず、帯が伸びて格子を押し出す）。シートは文が名指す
  let move_label = (n : Notice) => {
    match n.at() {
      // 行か列の丸ごとは、最初の行か列へ移る
      Some(r) if full_lines(r) is Some((axis, a, _)) =>
        lines_text(axis, a, a) + "へ移る"
      Some(r) => range_text(r) + " へ移る"
      None => "シートを開く"
    }
  }
  if list.length() == 1 {
    let go = if last.changed.reachable {
      Some((move_label(last), NoticeGo::Move(last.changed.sheet, last.at())))
    } else {
      None
    }
    return Some((notice_text(last.author, last.changed, current), go))
  }
  let who = if list.iter().all(n => n.author == last.author) {
    last.author.label()
  } else {
    "Claude とほかの画面で"
  }
  // 数えるのは変えた回数（event の数）。1 回の書き込みで何セルを変えたかは数えない
  let text = "\{who}\{list.length()}回変えた"
  if list.iter().any(n => n.author is Cli && n.listed) {
    return Some((text, Some(("一覧を開く", OpenList))))
  }
  match list.rev_iter().find_first(n => n.changed.reachable) {
    Some(n) =>
      Some(
        (
          text,
          Some(
            ("最後の所へ移る", NoticeGo::Move(n.changed.sheet, n.at())),
          ),
        ),
      )
    None => Some((text, None))
  }
}

///|
/// 帯の知らせを今の積み方と今のシートで描き直す。シートを開き直したときにも呼ぶ。
fn render_notice(app : App) -> Unit {
  let current = match app.sheet {
    Some(sv) => sv.name
    None => ""
  }
  match notice_view(app.flash.notices, current) {
    None => set_notice(false, "", "")
    Some((text, go)) =>
      set_notice(
        true,
        text,
        match go {
          Some((label, _)) => label
          None => ""
        },
      )
  }
}

///|
/// 帯の知らせのボタン（移る、一覧を開く）を押した。知らせを畳み、格子に focus を戻す。
fn notice_go(app : App) -> Unit {
  guard notice_view(app.flash.notices, "") is Some((_, Some((_, go)))) else {
    return
  }
  app.flash.notices = []
  render_notice(app)
  match go {
    NoticeGo::Move(sheet, at) => {
      focus_editor()
      go_to_flash(app, sheet, at)
    }
    OpenList => open_agent_changes(app)
  }
}

///|
/// エージェントの変更の一覧を空にした（この画面か、ほかの画面で）後に残す知らせ。Claude（CLI）の知らせは、一覧を空にした人が
/// 見たものとして消し、ほかの画面の知らせは一覧に載らないので残す。
fn notices_after_clear(notices : Array[Notice]) -> Array[Notice] {
  notices.filter(n => !(n.author is Cli))
}

///|
/// エージェントの変更の一覧を空にした。帯の Claude の知らせも消す。
fn agent_changes_cleared(app : App) -> Unit {
  app.flash.notices = notices_after_clear(app.flash.notices)
  render_notice(app)
}

///|
/// 帯の知らせを閉じた。格子に focus を戻す。
fn notice_close(app : App) -> Unit {
  app.flash.notices = []
  render_notice(app)
  focus_editor()
}

///|
/// 版を上げる event を受けた。ほかの書き手の変更なら、光らせる範囲に積み、次の描画で光らせるか帯に知らせる。
fn flash_event(app : App, kind : @view.ChangeKind, j : Json) -> Unit {
  // 使っている範囲は変わったかもしれない。開いているやりとりの番地は、取り直してから描き直す
  if !app.comments.used.is_empty() {
    app.comments.used.clear()
    ask_used(app)
  }
  let writes = match field(j, "agent_writes") {
    Some(Number(n, ..)) => Some(n.to_int())
    _ => None
  }
  agent_writes_event(app, writes)
  guard notice_of_event(kind, j, app.client) is Some(n) else { return }
  app.flash.flashes.push({
    sheet: n.changed.sheet,
    ranges: flash_ranges(n.changed.ranges),
    from: now(),
    pending: Some(n),
  })
  schedule(app)
}

///|
/// 版を上げる event の data j から、光らせて帯に積む知らせ。me はこの画面の名乗り（App.client）。自分の書き込み、
/// 名乗りの無い data（サーバーが client を付けない event）、変えた所を読めない data なら None。
/// エージェントの変更の一覧に載る（listed）のは、CLI の書き込みで listed_kinds の種類のときだけ。
fn notice_of_event(kind : @view.ChangeKind, j : Json, me : String) -> Notice? {
  guard str(field(j, "client")) is Some(client) &&
    author_of(client, me) is Some(author) &&
    changed_of_event(kind, j) is Some(changed) else {
    return None
  }
  Some({
    author,
    changed,
    listed: author is Cli &&
    (listed_kinds.contains(kind) || (kind is Fix && fixes_values(j))),
  })
}

///|
/// 光らせ直す。知らせから移った先に呼ぶ（移った後でも、どこが変わったかを目で追えるように）。
fn reflash(app : App, sheet : String, r : @core.Range) -> Unit {
  app.flash.flashes.push({ sheet, ranges: [r], from: now(), pending: None, })
  schedule(app)
}

///|
/// 知らせから移る。変えた所（範囲が無ければシートだけ）へ移り、格子の縦の中央に寄せて光らせ直す。
/// 移れなければ理由と直し方を帯に出す。
fn go_to_flash(app : App, sheet : String, at : @core.Range?) -> Unit {
  guard app.sheet is Some(sv) else { return }
  match link_move(app.tabs.names, sv.name, Some(sheet)) {
    Missing =>
      app.notify(n => {
        n.move_refused(
          "シート \{sheet} は消されたか、隠れているので移れない。帯のシートのタブから、今あるシートを開く",
        )
      })
    Here =>
      if at is Some(r) {
        let one = @core.Range::spanning(r.start, r.start)
        select_in_grid(app, sv, one, then=fn(app, sv) {
          center_cell(app, sv, r.start)
          reflash(app, sheet, r)
        })
      }
    Open(k) => {
      if at is Some(r) {
        app.select_after_open = Some({
          sel: @core.Range::spanning(r.start, r.start),
          flash: Some(r),
        })
      }
      open_sheet(app, k)
    }
  }
}

///|
/// 光っている範囲を、薄れていく枠で描く。draw_selection の後に呼ぶ。見えているかをまだ決めていない範囲は、
/// ここで決め、見えていなければ帯に知らせる。光り終えたものは捨て、残っていれば次の描画を頼む。
fn draw_flashes(app : App, sv : SheetView, vw : Double, vh : Double) -> Unit {
  let t = now()
  app.flash.flashes = app.flash.flashes.filter(f => t - f.from < flash_ms)
  if app.flash.flashes.is_empty() {
    return
  }
  let pos = scroll_pos()
  let (sx, sy) = (pos[0], pos[1])
  let color = grid_theme_color("--info")
  let covers = flash_covers()
  for f in app.flash.flashes {
    if f.pending is Some(n) {
      f.pending = None
      if !flash_seen(sv, f.sheet, f.ranges, sx, sy, vw, vh, covers) {
        app.flash.notices.push(n)
        render_notice(app)
        announce(notice_text(n.author, n.changed, sv.name), false)
      }
    }
    if f.sheet != sv.name {
      continue
    }
    let alpha = flash_alpha(t - f.from)
    for r in f.ranges {
      guard flash_rect(sv, r, sx, sy, vw, vh)
        is Some(((x0, y0, x1, y1), (cx, cy))) else {
        continue
      }
      clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
      // clip_end が戻す
      set_alpha(app.ctx, alpha)
      stroke_rect(
        app.ctx,
        x0 + 1.5,
        y0 + 1.5,
        x1 - x0 - 3.0,
        y1 - y0 - 3.0,
        color,
        3.0,
      )
      clip_end(app.ctx)
    }
  }
  schedule(app)
}

///|
/// 光り始めてから elapsed ミリ秒の濃さ。flash_hold_ms までは濃いまま、flash_ms までに 0 へ薄れる。
fn flash_alpha(elapsed : Double) -> Double {
  if elapsed <= flash_hold_ms {
    1.0
  } else {
    @cmp.maximum(
      0.0,
      1.0 - (elapsed - flash_hold_ms) / (flash_ms - flash_hold_ms),
    )
  }
}

///|
/// ほかの書き手の変更の見せ方。
priv struct Flashes {
  /// 光らせている範囲
  mut flashes : Array[Flash]
  /// 帯の下に積んだ知らせ。人が移るか閉じるまで残す
  mut notices : Array[Notice]
}

///|
/// 直しの data j の fixed に、値の直し（after を持つ。書式の直しはエージェントの変更の一覧に載らない）があるか。
fn fixes_values(j : Json) -> Bool {
  match field(j, "fixed") {
    Some(Array(list)) => list.iter().any(f => field(f, "after") is Some(_))
    _ => false
  }
}

///|
/// 直しの data j のうち、シート sheet の分。sheet の直しがあれば、data の sheet をそれにし、fixed をそのシートに絞り、
/// 値の直しを set の返事と同じ written（at、before、after）にも入れる（衝突の札が読む）。無ければ j のまま。
fn fix_on_sheet(j : Json, sheet : String) -> Json {
  guard j is Object(o) && field(j, "fixed") is Some(Array(list)) else {
    return j
  }
  let mine = list.filter(f => str(field(f, "sheet")) == Some(sheet))
  guard !mine.is_empty() else { return j }
  let out = o.copy()
  out["sheet"] = Json::string(sheet)
  out["fixed"] = Json::array(mine)
  out["written"] = Json::array(mine.filter(f => field(f, "after") is Some(_)))
  Json::object(out)
}
