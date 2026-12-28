///|
/// サーバーが持つブックと、SSE でつないでいる画面。
/// 非同期の実行は 1 本のスレッドで順に進むので、書き換えと配信の間に、ほかの要求は割り込まない。
priv struct State {
  opened : Opened
  book : @core.Workbook
  /// ブックの再計算。番地のずれる編集とシートの編集も、Calc::apply で当てる（apply_edit）
  calc : @calc.Calc
  colors : @core.ColorContext
  /// 版ごとの控え。State::memo で引く
  memo : Memo
  listeners : Array[@http.ServerConnection]
  /// 開いてから、計算できない式の値が古いまま残ったことがあるか（開いたときの recalc_missing か、
  /// 書き込みの set_cell の Report.stale）。保存で fullCalcOnLoad を立てるかを決める。
  /// 一度立ったら下ろさない。Book::save は毎回、開いたときの元の zip から書くので、前の保存で立てた印は残らない。
  mut stale : Bool
  /// ディスクの xlsx に入っている行の編集とシートの編集の数（ブックの line_edits と sheet_edits の先頭から）。
  /// xcel save が通るたびに今の数にする。コメントのファイルを、ディスクの xlsx の名前と番地で書くのに使う（unsaved_edits）
  mut saved_line_edits : Int32
  mut saved_sheet_edits : Int32
  /// 起動したときの今の日付と時刻。開いたときの Calc（TODAY() と NOW()）と、画面と CLI に渡す今日（/api/book の today）、年を省いた日付の入力に使う
  now : Double
  /// このサーバーのビルドの印（@local.own_build）。起動したときに 1 回だけ読む。読めなければ None で、CLI は
  /// 名乗らないサーバーとして書き込みを送らない
  build : String?
}

///|
/// 版ごとの控え。持つものはどれも、その版のブックの値、書式、規則だけで決まる（TODAY() と NOW() は起動したときの値に
/// 決まっている）。ブックはそれらを変える書き込みのたびに版を上げ、版は上がるだけなので、版が変われば全部を捨てる。
/// 控えごとに捨てる条件を書き込みの口に書かない。口が増えるたびに捨て漏れが出る。
priv struct Memo {
  mut version : Int32
  /// シートの名前から、条件付き書式の表。表は重複と一意の規則の値の数も控える。初めて塊を取ったときに作る。
  /// 式の評価器は部分木の値を控え、版の中でも塊ごとに作り直すので、ここに持たない
  plans : Map[String, @core.CfPlan]
  /// 最後に答えた cf の問い（POST /api/read）の（問いの JSON の文字、答え）
  mut cf_answer : (String, Json)?
  /// シートの名前から、ハイパーリンクの部品の（範囲, 行き先）。初めて聞かれたときに作る（State::part_links）
  links : Map[String, Array[(@core.Range, String)]]
}

///|
/// 版 version の控え。前に引いた版と違えば、空にしてから返す。
fn State::memo(self : State, version : Int32) -> Memo {
  if self.memo.version != version {
    self.memo.version = version
    self.memo.plans.clear()
    self.memo.cf_answer = None
    self.memo.links.clear()
  }
  self.memo
}

///|
/// ブックをどこから開いたか。
priv enum Opened {
  /// 手で組み立てたブック。ファイルが無いので保存できない
  Built(@core.Workbook)
  /// place は開いたファイルの置き場（名前の変更で path が替わる）。保存は今の path へ上書きする
  File(place~ : BookPlace, book~ : @xlsx.Book)
}

///|
fn Opened::workbook(self : Opened) -> @core.Workbook {
  match self {
    Built(wb) => wb
    File(book~, ..) => book.workbook
  }
}

///|
/// 開いたファイルのあるフォルダ（/files/ の起点）。手で組み立てたブックは None。
fn Opened::dir(self : Opened) -> String? {
  self
  .path()
  .map(p => {
    match p.rev_split_once("/") {
      Some(("", _)) => "/"
      Some((d, _)) => d.to_owned()
      None => "."
    }
  })
}

///|
/// 開いたファイルの今の絶対パス。手で組み立てたブックは None。
fn Opened::path(self : Opened) -> String? {
  self.place().map(p => p.path)
}

///|
/// 開いたファイルの置き場。手で組み立てたブックは None。
fn Opened::place(self : Opened) -> BookPlace? {
  match self {
    Built(_) => None
    File(place~, ..) => Some(place)
  }
}

///|
/// 画面の上の帯とタブの題に出すファイル名。手で組み立てたブックは demo.xlsx。
fn State::file(self : State) -> String {
  match self.opened.place() {
    Some(p) => p.file()
    None => "demo.xlsx"
  }
}

///|
/// 開いたときに選ばれていたシートの名前（xlsx の activeTab）。手で組み立てたブックは None。
fn Opened::active_sheet(self : Opened) -> String? {
  match self {
    Built(_) => None
    File(book~, ..) => book.active_sheet()
  }
}

///|
/// 書き込みで書式を足してよいか。styles.xml の無いブックで足すと、保存が断られて、ほかの変更も保存できなくなる。
fn Opened::can_add_formats(self : Opened) -> Bool {
  match self {
    Built(_) => true
    File(book~, ..) => book.can_add_formats()
  }
}

///|
/// 計算し直した結果に古いまま残した式があれば、サーバーの古さの印を立てる（下ろすのは計算し直したとき）。
fn State::note_stale(self : State, report : @calc.Report) -> Unit {
  if !report.stale.is_empty() {
    self.stale = true
  }
}

///|
/// ブックを再計算してから持つ。now は NOW() が返す今の日付と時刻（1900 年基準のシリアル値）で、
/// TODAY() はその整数部。
/// FIXME: now は起動したときに決める。動かし続けると NOW() は起動した時刻のまま、日をまたぐと TODAY() が前の日のまま。
fn State::new(opened : Opened, now : Double, build~ : String? = None) -> State {
  let book = opened.workbook()
  let calc = @calc.Calc::new(book, today=now.floor().to_int(), now~)
  let report = calc.recalc_missing()
  {
    opened,
    book,
    calc,
    colors: book_colors(book),
    memo: { version: 0, plans: Map([]), cf_answer: None, links: Map([]), },
    listeners: [],
    stale: !report.stale.is_empty(),
    saved_line_edits: 0,
    saved_sheet_edits: 0,
    now,
    build,
  }
}

///|
/// ブックをディスクに書けた。書いたバイト列に入れた行の編集の数（lines）とシートの編集の数（sheets）まで
/// ディスクに入ったとみなし、コメントのディスクの名前と番地を揃える。
fn State::saved_through(
  self : State,
  lines : Int32,
  sheets : Int32,
  comments : @comment.Comments,
) -> Unit {
  self.saved_line_edits = lines
  self.saved_sheet_edits = sheets
  comments.saved(self.unsaved_edits())
}

///|
/// まだディスクの xlsx に入っていない行の編集とシートの編集。当てた順。
fn State::unsaved_edits(self : State) -> ArrayView[@core.BookEdit] {
  let lines = self.book.line_edits()
  let out : Array[@core.BookEdit] = []
  let mut next = self.saved_line_edits
  // シートの編集は、当てた時点の行の編集の数（at）を持つ。その数までの行の編集の後に並べる
  for i, e in self.book.sheet_edits() {
    let (at, edit) = e
    if i < self.saved_sheet_edits {
      continue
    }
    while next < at {
      out.push(Lines(lines[next].0, lines[next].1))
      next += 1
    }
    out.push(Sheet(edit))
  }
  while next < lines.length() {
    out.push(Lines(lines[next].0, lines[next].1))
    next += 1
  }
  out[:]
}

///|
fn header_map(
  pairs : Array[(String, String)],
) -> Map[@http.CaseInsensitiveString, String] {
  let m = Map([])
  for p in pairs {
    m.set(@http.CaseInsensitiveString(p.0), p.1)
  }
  m
}

///|
/// 開いたときに選ばれていたシート name が、開いた後のシートの編集 edits の後に持つ名前。消されていれば None。
/// 選ばれていたシートを状態に持たず、ブックが記録したシートの編集から導く。
fn active_after_edits(name : String, edits : Array[@core.SheetEdit]) -> String? {
  let mut cur = name
  for e in edits {
    match @core.sheet_after(cur, e) {
      Named(n) => cur = n
      Gone => return None
    }
  }
  Some(cur)
}

///|
/// ブックで今、循環参照になっているセル（@view.circular_json の形）。書き込みと行の編集の返事、GET /api/book に入れる。
/// 直さないと壊れたままなので、頼まれなくてもいつも出す（docs/requirements.md の「検査は2段にする」）。
fn State::circular_json(self : State) -> Json {
  @view.circular_json(self.calc.circular().map(k => (k.sheet, k.at)))
}

///|
/// シートの塊 (r, c) のセル。r と c は塊の番号で、範囲の外なら None。version は今の版（Edits の version）。
fn State::chunk_json(
  self : State,
  sheet : @core.Sheet,
  r : Int32,
  c : Int32,
  version : Int32,
) -> Json? {
  guard chunk_range(r, c) is Some(range) else { return None }
  let plans = self.memo(version).plans
  let plan = match plans.get(sheet.name()) {
    Some(p) => p
    None => {
      let p = @core.CfPlan::new(sheet)
      plans.set(sheet.name(), p)
      p
    }
  }
  // 評価器は塊ごとに作る。評価器は規則の式の部分木の値を控えるので、書き込みの後まで持つと古い値で塗る
  let cf = (plan, self.calc.cf_evaluator(sheet.name()))
  let chunk = @view.grid_chunk(
    self.book,
    sheet,
    range,
    self.colors,
    if cf.0.is_empty() {
      None
    } else {
      Some(cf)
    },
  )
  let links = @view.chunk_links(
    sheet,
    range,
    self.part_links(sheet.name(), version),
    at => self.calc.hyperlink_target(sheet.name(), at),
  )
  if chunk is Object(o) && !links.is_empty() {
    o["links"] = @view.links_json(links)
  }
  Some(chunk)
}

///|
/// シート name のハイパーリンクの部品の（範囲, 行き先）。版ごとに 1 回だけ作る（@xlsx.Book::hyperlinks は、保存と同じ
/// 当て直しで今の範囲を出す）。
fn State::part_links(
  self : State,
  name : String,
  version : Int32,
) -> Array[(@core.Range, String)] {
  let memo = self.memo(version)
  if memo.links.get(name) is Some(l) {
    return l
  }
  let links = opened_links(self.opened, name)
  memo.links[name] = links
  links
}

///|
/// 開いたブックのシート name の、ハイパーリンクの部品の（範囲, 行き先）。手で組み立てたブックは空。部品を読めなければ、
/// 理由を標準エラーに出して空にする（リンクを開けないだけで、セルの値と見た目は出せるため）。
fn opened_links(opened : Opened, name : String) -> Array[(@core.Range, String)] {
  match opened {
    Built(_) => []
    File(book~, ..) =>
      book.hyperlinks(name).map(h => (h.range, h.target)) catch {
        e => {
          eprintln(
            "シート \{name} のハイパーリンクの部品を読めなかったので、リンクを開けない: \{e}",
          )
          []
        }
      }
  }
}

///|
/// 塊 (r, c) が覆うセルの範囲。行は r * CHUNK_ROWS から、列は c * CHUNK_COLS から。
/// シートの端（MAX_ROWS、MAX_COLS）で切る。負の番号と、端の外から始まる塊は None。
fn chunk_range(r : Int32, c : Int32) -> @core.Range? {
  if r < 0 || c < 0 {
    return None
  }
  let row0 = r * @view.CHUNK_ROWS
  let col0 = c * @view.CHUNK_COLS
  if row0 >= @core.MAX_ROWS || col0 >= @core.MAX_COLS {
    return None
  }
  Some({
    start: { row: row0, col: col0, },
    end: {
      row: @cmp.minimum(row0 + @view.CHUNK_ROWS, @core.MAX_ROWS) - 1,
      col: @cmp.minimum(col0 + @view.CHUNK_COLS, @core.MAX_COLS) - 1,
    },
  })
}

///|
/// SSE の口。つないだままにし、20 秒ごとにコメントの行を送って、切れたことに気づけるようにする。
async fn State::subscribe(self : State, conn : @http.ServerConnection) -> Unit {
  conn.send_response(
    200,
    "OK",
    extra_headers=header_map([
      ("content-type", "text/event-stream"),
      ("cache-control", "no-cache"),
    ]),
  )
  conn.write(@utf8.encode("event: hello\ndata: {}\n\n"))
  conn.flush_partial_data()
  self.listeners.push(conn)
  defer self.listeners.retain(fn(c) { !physical_equal(c, conn) })
  while true {
    @async.sleep(20000)
    let alive = try {
      conn.write(@utf8.encode(": beat\n\n"))
      conn.flush_partial_data()
      true
    } catch {
      _ => false
    }
    if !alive {
      break
    }
  }
}

///|
/// つないでいる画面へ 1 件流す。書けなかった接続（画面を閉じた、読み直した）は配信先から外す。
/// WHY 例外をここで止める: 止めないと、書き込みを頼んだ POST /api/set の処理まで例外が抜け、
/// サーバーは返事を書かずにその接続を閉じていた（切れた SSE が次の beat で外れるまでの最大 20 秒）。
async fn State::broadcast(self : State, line : String) -> Unit {
  let alive = deliver(self.listeners, async fn(c) {
    c.write(@utf8.encode(line))
    c.flush_partial_data()
  })
  self.listeners.clear()
  self.listeners.append(alive)
}

///|
/// 接続ごとに write を呼び、例外を出さなかった接続だけを返す。例外は外へ出さない。
async fn[C] deliver(subs : Array[C], write : async (C) -> Unit) -> Array[C] {
  let alive = []
  for c in subs {
    let ok = try {
      write(c)
      true
    } catch {
      _ => false
    }
    if ok {
      alive.push(c)
    }
  }
  alive
}

///|
/// 塗りと文字の色を #RRGGBB にするときの配色。ブックの theme1.xml と indexedColors（src/xlsx が読む）を使い、
/// テーマの無いブック（--demo、テーマの部品の無い xlsx）だけ、Office の 2013 以降の既定の配色にする。
fn book_colors(book : @core.Workbook) -> @core.ColorContext {
  let colors = book.styles.colors()
  if colors.theme.is_empty() {
    { ..colors, theme: office_theme, }
  } else {
    colors
  }
}

///|
let office_theme : Array[UInt32] = [
  0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000,
  0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72,
]
