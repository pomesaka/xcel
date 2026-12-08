///|
/// 書式の帯。選んだ範囲の全部のセルに、POST /api/format で 1 つの項目を当てる。元に戻すは書式の 1 歩（Step::Format）。
/// 帯のボタンには打つ先のセルの書式を出す（範囲に違う書式が混ざっていても、打つ先だけを見る。Excel と同じ）。

///|
/// 帯の 1 つの操作。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum FormatAction {
  /// 太字を切り替える（⌘B）。打つ先のセルが太字なら外し、そうでなければ付ける（Excel と同じ）
  ToggleBold
  /// 塗り。単色か、塗りを外す
  Fill(@core.FillPatch)
  /// 横の揃え。打つ先がもう同じ揃えなら標準に戻す（Excel と同じ）
  Align(@core.HAlign)
  /// 表示の形式の文字（`0.00`、`yyyy/mm/dd`）
  NumFmt(String)
  /// 範囲に罫線を引くか消す。サーバーがセルごとの辺に開く（範囲の外隣のセルも替わる）
  Border(@core.RangeBorder)
}

///|
/// 帯のボタンの kind と arg（setup_format_bar）から。JS との境で 1 回だけ読む。読めなければ None。
fn FormatAction::parse(kind : String, arg : String) -> FormatAction? {
  match kind {
    "bold" => Some(ToggleBold)
    "fill" => @view.parse_fill(arg).map(f => Fill(f))
    "align" => @view.parse_align(arg).map(a => Align(a))
    "num" if arg != "" => Some(NumFmt(arg))
    // arg は "<操作> <線>"（border_items の 2 つ目）
    "border" =>
      match arg.split(" ").to_array() {
        [op, line] =>
          match
            (
              @view.parse_border_op(op.to_owned()),
              @view.parse_border_line(line.to_owned()),
            ) {
            (Some(op), Some(line)) => Some(Border({ op, line, }))
            _ => None
          }
        _ => None
      }
    _ => None
  }
}

///|
/// 打つ先のセルの書式。GET /api/cell の format（@view.CellFormatView::to_json）を読んだもの。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct FormatState {
  bold : Bool
  /// 単色の塗りの `#RRGGBB`。塗りが無ければ None
  fill : String?
  /// 横の揃え。帯のボタンに無い揃え（繰り返し、両端など）は None
  align : @core.HAlign?
  /// 表示の形式の文字。番号がどこにも無い書式は None
  num_fmt : String?
}

///|
/// GET /api/cell の返事の format から。無いか読めなければ None。
fn FormatState::of_reply(reply : Json) -> FormatState? {
  guard field(reply, "format") is Some(f) &&
    field(f, "bold") is Some(True | False as b) else {
    return None
  }
  Some({
    bold: b is True,
    fill: match field(f, "fill") {
      Some(String(h)) => Some(h)
      _ => None
    },
    align: match field(f, "align") {
      Some(String(a)) => @view.parse_align(a)
      _ => None
    },
    num_fmt: match field(f, "num_fmt") {
      Some(String(code)) => Some(code)
      _ => None
    },
  })
}

///|
/// 操作を、範囲に当てる書式の差分にする。cur は打つ先のセルの書式で、まだ届いていなければ None
/// （太字は付け、揃えは押したものにする。もう一度押せば戻せる）。
fn format_patch(action : FormatAction, cur : FormatState?) -> @core.FormatPatch {
  let none : @core.FormatPatch = {
    num_fmt: None,
    bold: None,
    fill: None,
    horizontal: None,
    wrap: None,
  }
  match action {
    ToggleBold => {
      let bold = match cur {
        Some(c) => !c.bold
        None => true
      }
      { ..none, bold: Some(bold), }
    }
    Fill(f) => { ..none, fill: Some(f), }
    Align(a) => {
      let pressed = match cur {
        Some({ align: Some(now), .. }) => now == a
        _ => false
      }
      { ..none, horizontal: Some(if pressed { General } else { a }), }
    }
    NumFmt(code) => { ..none, num_fmt: Some(@core.NumFmtSpec::Code(code)), }
    // 罫線は差分でなく、本文の border で送る（format_selection）
    Border(_) => none
  }
}

///|
/// 小数の桁のボタンで当てる次の形式。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum DecimalsStep {
  /// 当てる形式の文字
  Next(String)
  /// 打つ先の形式は小数の桁を変えられない（日付、文字、桁の上限）。Excel と同じく何もしない
  Fixed
  /// 打つ先の形式がまだ届いていないか、どこにも無い番号。分からないまま当てると別の形式で上書きする
  Unknown
}

///|
/// 打つ先のセルの書式 cur と見えている文字 shown から、小数の桁を 1 つ増やす（up）か減らす次の形式。
fn decimals_step(cur : FormatState?, up : Bool, shown : String) -> DecimalsStep {
  guard cur is Some({ num_fmt: Some(code), .. }) else { return Unknown }
  match @core.step_decimals(code, up, shown~) {
    Some(next) => Next(next)
    None => Fixed
  }
}

///|
/// 罫線のメニューの項目（見せる名前, 引く罫線）。消す「罫線なし」は最後に置く。
/// 罫線なしは線を引かないが、本文の line は要るので Thin を入れる。
let border_items : Array[(String, @core.RangeBorder)] = [
  ("下罫線", { op: Bottom, line: Thin, }),
  ("上罫線", { op: Top, line: Thin, }),
  ("左罫線", { op: Left, line: Thin, }),
  ("右罫線", { op: Right, line: Thin, }),
  ("外枠", { op: Outside, line: Thin, }),
  ("格子", { op: All, line: Thin, }),
  ("太い外枠", { op: Outside, line: Medium, }),
  ("罫線なし", { op: NoBorder, line: Thin, }),
]

///|
/// 罫線のメニューの項目のボタンが送る arg（"<操作> <線>"）。FormatAction::parse の "border" が読み戻す。
fn border_arg(b : @core.RangeBorder) -> String {
  @view.border_op_name(b.op) +
  " " +
  (match b.line {
    Thin => "thin"
    Medium => "medium"
  })
}

///|
/// setup_format_bar に渡す罫線のメニューの JSON。[[名前, arg, 操作の名前（絵の辺）, 太いか], ...]。
fn border_menu_json() -> String {
  Json::array(
    border_items.map(b => {
      Json::array([
        Json::string(b.0),
        Json::string(border_arg(b.1)),
        Json::string(@view.border_op_name(b.1.op)),
        Json::boolean(b.1.line is Medium),
      ])
    }),
  ).stringify()
}

///|
/// 表示の形式のメニューの項目（名前, 書式の文字, 見本）。Excel の帯の「表示形式」の、よく使う形だけを名前で選ばせる。
let num_fmt_items : Array[(String, String, String)] = [
  ("標準", "General", "1234.5"),
  ("数値", "#,##0", "1,235"),
  ("小数2桁", "#,##0.00", "1,234.50"),
  ("通貨", "\"¥\"#,##0", "¥1,235"),
  ("パーセント", "0%", "45%"),
  ("日付", "yyyy/mm/dd", "2026/12/06"),
  ("時刻", "h:mm", "9:30"),
  ("文字列", "@", "001"),
]

///|
/// setup_format_bar に渡す表示の形式のメニューの JSON。[[名前, 書式の文字, 見本], ...]。
fn num_fmt_menu_json() -> String {
  Json::array(
    num_fmt_items.map(n => {
      Json::array([Json::string(n.0), Json::string(n.1), Json::string(n.2)])
    }),
  ).stringify()
}

///|
/// 表示の形式の文字が、メニューのどの項目か。項目に無い形式（ブックの独自の形式）は None。
fn num_fmt_name(code : String?) -> String? {
  guard code is Some(c) else { return None }
  match num_fmt_items.search_by(n => n.1 == c) {
    Some(i) => Some(num_fmt_items[i].0)
    None => None
  }
}

///|
/// 帯の塗りの見本。セルに書く中身の色で、テーマの役割でない。名前は読み上げと title に使う。
let fill_swatches : Array[(String, String)] = [
  ("黄", "#FFFF00"),
  ("薄い黄", "#FFF2CC"),
  ("薄い橙", "#FCE4D6"),
  ("薄い赤", "#FFC7CE"),
  ("薄い緑", "#E2EFDA"),
  ("薄い青", "#DDEBF7"),
  ("青", "#4472C4"),
  ("灰", "#D9D9D9"),
]

///|
/// 塗りのボタンの読み上げの名前。見本に無い色は番号で言う。
fn fill_label(fill : String?) -> String {
  match fill {
    None => "塗りの色、今は塗りなし"
    Some(hex) =>
      match fill_swatches.search_by(s => s.1 == hex.to_upper()) {
        Some(i) => "塗りの色、今は\{fill_swatches[i].0}"
        None => "塗りの色、今は \{hex}"
      }
  }
}

///|
/// 帯のボタンに、打つ先のセルの書式を写す。シートを開いていなければ押せなくする。
/// 打つ先の書式が届く前（None）は、前の表示を残す（選び直すたびにボタンがちらつかないように）。
fn render_format(app : App) -> Unit {
  guard app.sheet is Some(_) else {
    render_format_bar(true, "", false, "", "", fill_label(None), "", "")
    return
  }
  guard app.cell.format() is Some(s) else { return }
  render_format_bar(
    false,
    format_refusal(app.book.can_format).unwrap_or(""),
    s.bold,
    s.fill.unwrap_or(""),
    match s.align {
      Some(Left) => "left"
      Some(Center) => "center"
      Some(Right) => "right"
      _ => ""
    },
    fill_label(s.fill),
    s.num_fmt.unwrap_or(""),
    num_fmt_name(s.num_fmt).unwrap_or(""),
  )
}

///|
/// 帯の、書式でないボタンのうち描くたびに合わせるものの状態。
#derive(Eq)
priv struct BandButtons {
  /// 元に戻すとやり直すを押せるか（history_buttons）
  undo : Bool
  redo : Bool
  /// シートを開いているか（「フィルター」を押せるか）
  sheet : Bool
  /// 開いているシートにオートフィルターがあるか（「フィルター」の aria-pressed）
  filter : Bool
}

///|
/// 帯の「元に戻す」「やり直す」「フィルター」を、元に戻すの列と開いているシートに合わせる。
/// 描くたびに呼び、前に写したものと同じなら DOM に触れない。
fn render_band(app : App) -> Unit {
  let (undo, redo) = history_buttons(app.history)
  let now = {
    undo,
    redo,
    sheet: app.sheet is Some(_),
    filter: app.sheet is Some({ filter: Some(_), .. }),
  }
  if app.band_shown == Some(now) {
    return
  }
  app.band_shown = Some(now)
  render_band_buttons(now.undo, now.redo, now.sheet, now.filter)
}

///|
/// 書式を変えられないブックの理由。/api/book の can_format が偽なら、その理由の文。
fn format_refusal(can_format : Bool) -> String? {
  if can_format {
    None
  } else {
    Some(
      "このブックは styles.xml を持たないので、書式を変えられない",
    )
  }
}

///|
/// 打つ先のセルの書式だけを取り直す（編集の間に書式が変わったとき。数式バーの中身は取り直さない）。
fn load_format(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let seq = app.cell.seq
  fetch_text(
    @view.Route::Cell,
    [("name", sv.name), ("at", app.sel.cursor.to_a1())],
    app.token,
    fn(status, body) {
      // 選び直したか、打つ先の中身がまだ届いていなければ捨てる。
      // FIXME: 待っている間に書式が変わると、届く /api/cell の返事が変わる前の書式を持ち、それが残る
      // （規則の CellLoad.rule_stale に当たる印が書式に無い。前の作りでも、後から届く返事が上書きしていた）
      guard status == 200 && app.cell.current(seq) is Some(i) else { return }
      let j = @json.parse(body) catch { _ => Json::null() }
      i.format = FormatState::of_reply(j)
      render_format(app)
    },
  )
}

///|
/// 帯のボタンの操作。kind は bold、fill、align、num、border、merge、unmerge、undo、redo、filter、arg はその値。
fn format_action(app : App, kind : String, arg : String) -> Unit {
  if kind == "undo" || kind == "redo" {
    // ⌘Z は打っている途中なら打った文字を戻す（key_action の Pass）。ボタンが書いたセルを戻すと、同じ名前で別のものを戻す
    if app.is_editing() {
      app.notify(n => {
        n.refused(
          "打っている途中は元に戻さない。Enter で確定するか Esc で取り消してから押す",
        )
      })
      return
    }
    revert(app, if kind == "undo" { Undo } else { Redo })
  } else if kind == "filter" {
    toggle_filter(app)
  } else if kind == "merge" {
    merge_selection(app, Merge)
  } else if kind == "unmerge" {
    merge_selection(app, Unmerge)
  } else if kind == "decimals" {
    decimals_selection(app, arg == "up")
  } else if FormatAction::parse(kind, arg) is Some(action) {
    format_selection(app, action)
  }
}

///|
/// 選んだ範囲に書式を当てる。広すぎる範囲は送らず帯に断りを出す（サーバーも断るが、送る前に分かる）。
/// 書式は打っている文字を変えないので、編集の間も当てる。
fn format_selection(app : App, action : FormatAction) -> Unit {
  guard app.sheet is Some(sv) else { return }
  // 帯は押せなくしてあるが、⌘B はキーから来る
  if format_refusal(app.book.can_format) is Some(why) {
    app.notify(n => n.refused(why))
    return
  }
  let m = app.range(sv)
  let area = (m.r1 - m.r0 + 1).to_int64() * (m.c1 - m.c0 + 1).to_int64()
  if area > @view.cell_write_limit.to_int64() {
    app.notify(n => {
      n.refused(
        "書式を変えられない。範囲が \{group_digits(@view.cell_write_limit)} セルを超えている。範囲を分けて当て直す",
      )
    })
    return
  }
  let body = @view.FormatBody::Apply(
    sheet=sv.name,
    range={ start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
    patch=format_patch(action, app.cell.format()),
    border=match action {
      Border(b) => Some(b)
      _ => None
    },
    base=Some(app.version),
  )
  send_step(
    app,
    FormatApi,
    body.to_json(),
    fn(step) {
      app.history.wrote(step)
      // 当てた結果は格子に出るので、画面には出さず読み上げだけにする
      announce("\{sheet_address(sv, m)} の書式を変えた", false)
    },
    fn() { () },
  )
}

///|
/// 小数の桁のボタン。打つ先のセルの形式から次の形式を決め、選んだ範囲に表示の形式として当てる。
/// 当てた後は打つ先の形式を次の形式と見なす（返事と取り直しを待たずに続けて押しても、同じ形式を 2 度送らない）。
fn decimals_selection(app : App, up : Bool) -> Unit {
  guard app.sheet is Some(sv) else { return }
  let shown = match sv.cell(app.sel.cursor.row, app.sel.cursor.col) {
    Some(d) => d.text
    None => ""
  }
  match decimals_step(app.cell.format(), up, shown) {
    Next(next) => {
      format_selection(app, NumFmt(next))
      if app.cell.info() is Some({ format: Some(s), .. } as i) {
        i.format = Some({ ..s, num_fmt: Some(next), })
      }
    }
    Fixed =>
      announce(
        "この表示の形式は小数の桁を変えられない", false,
      )
    Unknown =>
      announce(
        "打つ先のセルの表示の形式を読み込んでいる途中なので、小数の桁を変えなかった。もう一度押す",
        false,
      )
  }
}

///|
/// 0 以上の数を、3 桁ごとに , で区切る（65,536）。断りの文で、桁の多い数を読み違えないように。
fn group_digits(n : Int32) -> String {
  let s = n.to_string()
  let b = StringBuilder()
  for i, ch in s {
    if i > 0 && (s.length() - i) % 3 == 0 {
      b.write_char(',')
    }
    b.write_char(ch)
  }
  b.to_string()
}
