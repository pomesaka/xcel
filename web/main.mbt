///|
/// 1 つのセルの見た目。サーバーの /api/cells の塊を @view.each_chunk_cell で読んだ 1 件（@view.ChunkCell）を写したもの。
priv struct CellData {
  text : String
  fill : String?
  color : String?
  /// @view.ChunkCell の flags（xf の見た目とセルの flags を合わせた和）。
  flags : Int32
  /// 罫線。無ければ None。
  borders : Sides?
  /// 文字の幅。初めて描くときに測って持つ。負なら未だ測っていない。
  mut width : Double
  /// 折り返すセル（FLAG_WRAP）の、分けた行と、分けたときの幅（wrap_lines）。幅が変われば分け直す
  mut wrapped : (Double, Array[String])?
}

///|
/// 結合セルの範囲（両端を含む）。選んだ範囲（selection_range）も同じ形で持つ。
/// Debug は wbtest の assert_eq だけが使うので、本体のビルドの「使っていない実装」の警告を止める。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Merge {
  r0 : Int32
  c0 : Int32
  r1 : Int32
  c1 : Int32
}

///|
/// 画面が持つシート。形は /api/sheet から、セルは塊ごとに /api/cells から取る。
priv struct SheetView {
  name : String
  rows : Axis
  cols : Axis
  freeze_rows : Int32
  freeze_cols : Int32
  /// 固定（/api/sheet の freeze）。freeze_rows と freeze_cols は描くために行と列の数で切り詰めた値で、こちらは
  /// サーバーの値のまま。固定を変える本文の expect にする
  freeze : @core.Freeze?
  merges : Array[Merge]
  chunk_rows : Int32
  chunk_cols : Int32
  /// 行の番号から、列の番号からセル。取った塊の分だけ入る。
  cells : Map[Int32, Map[Int32, CellData]]
  /// 塊の番号（chunk_key）から、取り終えたら true、取りにいっている間は false。
  /// 取れなかった塊も false のまま残し、取り直さない（失敗は帯に出す）。
  chunks : Map[Int32, Bool]
  /// 塊の番号（chunk_key）から、その塊のセルのリンクの行き先（塊の links。@view.chunk_links の並び）。
  /// ⌘-クリックで、返事を待たずにその場で開くために持つ（link_ui.mbt）
  links : Map[Int32, Array[(@core.Range, String)]]
  /// 塊の番号から、最後に見える範囲に入った描画の番号（tick）。古いものから捨てる（evict_chunks）
  used : Map[Int32, Int32]
  /// 塊を取りにいく描画のたびに増やす
  mut tick : Int32
  /// change で塊を捨てるたびに増やす。古い要求の返事を捨てるのに使う。
  mut generation : Int32
  /// オートフィルター（/api/sheet の filter）。見出しのセルに ▼ を描く
  filter : SheetFilter?
  /// 書かれた行の高さ（ポイント。/api/sheet の row_heights の写し）。既定の高さの行は入らない。
  /// 中身に合わせるときに、送る本文の expect（今の高さ）にする（rows のピクセルから戻すと丸めでずれる）
  row_heights : Map[Int32, Double]
}

///|
/// 開いているブック。/api/book で知ること（take）と、保存の状態。
priv struct Book {
  /// 開いたファイルの名前（帯とタブの題に出す）
  mut file : String
  /// 書式を変えられるブックか（/api/book の can_format。styles.xml を持たないブックは偽）。
  mut can_format : Bool
  /// 開いているファイルの絶対パス（/api/book の path。--demo は空）。貼るときに、コピーした元が同じブックかを比べる
  mut path : String
  /// ブックが 1904 年基準か。打った日付をこの基準で読む。
  mut date1904 : Bool
  /// サーバーの今日（/api/book の today。1900 年基準のシリアル値）。打った `1/5` のような年を省いた日付をこの年にする。
  /// 届く前は None で、年を省いた日付は文字になる
  mut today : Int32?
  /// 最後に保存した版（サーバーの saved_version）。App の version がこれより大きければ保存していない変更がある
  mut saved_version : Int32
  /// 保存の返事を待っている
  mut saving : Bool
}

///|
fn Book::new() -> Book {
  {
    file: "",
    can_format: false,
    path: "",
    date1904: false,
    today: None,
    saved_version: 0,
    saving: false,
  }
}

///|
/// /api/book の返事 r から、ブックのファイル、書式を変えられるか、日付の基準と今日を読む。開いたときと、つなぎ直した
/// とき（起動し直したサーバーは別のブックを開いていることがある）に呼ぶ。保存した版は呼ぶ側が決める。
fn Book::take(self : Book, r : @view.BookReply) -> Unit {
  self.file = r.file
  self.date1904 = r.date1904
  self.today = Some(r.today)
  self.can_format = r.can_format
  self.path = r.path.unwrap_or("")
}

///|
/// 打った日付を読む基準。
fn Book::date_system(self : Book) -> @core.DateSystem {
  if self.date1904 {
    Date1904
  } else {
    Date1900
  }
}

///|
/// シートのタブ。
priv struct Tabs {
  /// タブに出すシートの名前（非表示のシートは入れない）。
  names : Array[String]
  /// 非表示も含めた全部のシートの名前。足すシートの既定の名前を、これと重ならないように決める。
  all_sheets : Array[String]
  /// タブを取り直した後に開くシート（足したシート、今のシートが消えたときの隣）。
  mut open_after_tabs : String?
  /// 今のシート。表示しているシートか、開く途中ならその開こうとしているシート。開く途中と名前の変更の直後は、
  /// app.sheet の名前がまだ古いので、形を取り直してよいかはこちらで決める（SheetOpen::begin_reload）。
  /// 開くのに失敗したら、表示しているシートに戻す（Tabs::open_failed）。
  /// 返事を待つ間に別のシートへ移ったかは、表示しているシートの名前で見る（App::still_open）
  mut tab : String
}

///|
/// シートを開くのに失敗した。今のシートを、表示しているシート（shown。まだ無ければ空）に戻す。
/// 戻さないと、開けなかったシートを今のシートとして指し続け、表示しているシートの形を取り直せなくなる。
fn Tabs::open_failed(self : Tabs, shown : String?) -> Unit {
  self.tab = shown.unwrap_or("")
}

///|
fn Tabs::new() -> Tabs {
  { names: [], all_sheets: [], open_after_tabs: None, tab: "", }
}

///|
/// 開いているシートの取り込みの状態。開くたび、形を取り直すたびに回の番号を上げて遅れて届いた古い返事を捨て、
/// 取りに行っている塊を数え、開いてから見える範囲の塊がそろうまでを測る。
priv struct SheetOpen {
  /// シートを開くたびに増やす。古い /api/sheet の返事を捨てるのに使う。
  mut seq : Int32
  /// 形を取り直すたびに増やす。続けて取り直したとき、先に頼んだ小さい形の返事が後から届いても使わない。
  mut layout_seq : Int32
  /// シートを開いてから、見える範囲の塊がそろうまでを測る。
  mut opened_at : Double
  /// 取りに行っている塊の数（開いた直後に限らず、スクロールで取る塊も数える）
  mut in_flight : Int32
  /// 開いてから塊がそろうまでの時間を、もう報告したか
  mut measured : Bool
}

///|
/// 返事を待つ前に取る、開いているシートの控え（SheetOpen::mark）。返事が届いたときに SheetOpen::still で、待つ間に
/// 別のシートかブックを開いたか、今のシートの名前が変わったか（名前の変更は開き直さず、seq を上げない）を見分ける。
priv struct OpenMark {
  seq : Int32
  sheet : String
}

///|
/// sheet を開いている今の控え。
fn SheetOpen::mark(self : SheetOpen, sheet : String) -> OpenMark {
  { seq: self.seq, sheet, }
}

///|
/// 控えを取ったときと同じシートを、開き直さずに開いたままか。now は今開いているシートの名前（無ければ None）。
fn SheetOpen::still(self : SheetOpen, m : OpenMark, now : String?) -> Bool {
  self.seq == m.seq && now == Some(m.sheet)
}

///|
/// 形を取り直す控え（SheetOpen::begin_reload）。返事が届いたときに SheetOpen::reload_landed で、待つ間に別のシートを
/// 開いたか、今のシートの名前が変わったか、後からもう一度取り直したかを見分ける。
priv struct ReloadMark {
  open : OpenMark
  layout : Int32
}

///|
/// シート name の形を取り直し始める。今のシート（now。開く途中なら開こうとしているシート）が name でなければ None で、
/// 取り直さない（返事の後に、送ったときのシートの形で今のシートを置き換えないため。name のシートは開くときに形を取る）。
fn SheetOpen::begin_reload(
  self : SheetOpen,
  name : String,
  now : String,
) -> ReloadMark? {
  guard name == now else { return None }
  self.layout_seq += 1
  Some({ open: self.mark(name), layout: self.layout_seq, })
}

///|
/// 控え m の形の返事を、今のシート（now）に入れてよいか。
fn SheetOpen::reload_landed(
  self : SheetOpen,
  m : ReloadMark,
  now : String,
) -> Bool {
  self.still(m.open, Some(now)) && m.layout == self.layout_seq
}

///|
/// sv を開いている今の控え。
fn App::mark_open(self : App, sv : SheetView) -> OpenMark {
  self.open.mark(sv.name)
}

///|
/// 控えを取ったときと同じシートを開いたままなら、そのシート。
fn App::still_open(self : App, m : OpenMark) -> SheetView? {
  match self.sheet {
    Some(now) if self.open.still(m, Some(now.name)) => Some(now)
    _ => None
  }
}

///|
fn SheetOpen::new() -> SheetOpen {
  { seq: 0, layout_seq: 0, opened_at: 0.0, in_flight: 0, measured: false, }
}

///|
priv struct App {
  token : String
  ctx : Ctx
  /// 開いているブック
  book : Book
  /// シートのタブ
  tabs : Tabs
  mut sheet : SheetView?
  open : SheetOpen
  /// 次の描画を予約したか（requestAnimationFrame を 1 回にまとめる。開くこととは関わらない）
  mut frame_pending : Bool
  /// 帯の吹き出しに出す知らせ（notices.mbt）。変えるのは App::notify だけで、帯へは描画の予約の中で写す
  mut notices : Notices
  /// 帯に最後に写した知らせの文（render_notices）。同じなら DOM に書かない
  mut notices_shown : String
  /// 書き込みで名乗る id。この id を x-xcel-client のヘッダーで送った書き込みを、サーバーは人の変更として記録する。
  client : String
  /// 知っている中で最新のブックの版。書き込みに base として付ける。
  mut version : Int32
  /// 今の番地の並びの版（番地のずれる event で替える。control.mbt の shift_event）。version は、隠すと大きさの歩の
  /// 並びの版にもする（LineStep の layout）
  mut layout : @view.RowsLayout
  /// 選んでいるセル（打つ先）と範囲。変えるのは selection.mbt の関数の結果を入れるときだけ。
  mut sel : Selection
  /// 打つ先のセルの編集（web/edit のパッケージ）。打っている間の参照の差し込み、候補、衝突もここにある
  mut edit : Edit
  /// 入力規則の確かめの返事と答えを待つ間の、セルごとの最後の確定の番号と、答えを待つ断りの列（checks.mbt）
  checks : Checks
  /// 格子で掴んでいる操作（gesture.mbt）
  mut gesture : Gesture
  /// 打つ先のセルの中身（/api/cell の返事。cell_load.mbt）。届く前の F2 は、届いてから中身を前へ足す（Typing.waiting）
  cell : CellLoad
  /// 書き込みの列。返事を待つ数と、その間に押した元に戻すとやり直す（writes.mbt）
  mut writes : Writes
  /// ⌘矢印の端をサーバーに聞いている間は Some。中身は、その間に押した選択を動かすキーの動き（Move、Advance、Extend、
  /// Edge、RowStart、SheetStart、Page）で、返事の後に押した順に当てる（jump_to_edge）。聞いていないのに控えがある組は作れない
  mut edge_wait : Array[KeyAction]?
  history : History
  /// 帯の「元に戻す」「やり直す」「フィルター」に最後に写した状態（render_band）。同じなら DOM に書かない
  mut band_shown : BandButtons?
  /// ほかの書き手の変更を光らせる範囲と、帯の下の知らせ（flash_ui.mbt）
  flash : Flashes
  /// エージェントの変更の一覧のパネル（agent_ui.mbt）
  agent : AgentPanel
  /// セルの右に出すメモの札（note_ui.mbt）
  note : NoteCard
  /// セルの下に出すリンクの札（link_ui.mbt）
  link : LinkCard
  /// ⌘A が値の続く範囲を聞いている間か（select_all.mbt）
  mut select_all_asking : Bool
  /// コメントのパネル。
  comments : CommentPanel
  /// 格子の右の置き場に開いているパネル（side.mbt）
  mut side : Side
  /// シートを開いた後に選ぶ範囲。別のシートのコメント、リンク、知らせから移るときに使う。
  mut select_after_open : AfterOpen?
  /// シートの名前から、移ろうとした一番遠い行と列。格子を、値のある範囲の先だけでなく、ここの先まで描く
  /// （帯の知らせ、リンク、⌘-クリックで、値の無い遠いセルへ移れるように）
  reach : Map[String, @core.CellRef]
  /// コピーか切り取りをした範囲。点線で囲み、切り取りを 1 回だけ貼るのに使う
  mut clip : Clip?
  mut clip_seq : Int32
  /// 開いているメニュー（右クリックか ▼ のどちらか 1 つ。popup.mbt）
  mut popup : Popup
  /// ▼ を押した数。押しごとの番号にし、遅れて届いた前の押しの返事を見分ける（Popup の FilterLoading）
  mut filter_presses : Int32
  /// 検索と置換の面（find_ui.mbt）
  find : FindState
}

///|
/// シートを開いた後に選ぶ範囲と、光らせ直す範囲。開けなかったか、ほかのシートを開いたら捨てる。
priv struct AfterOpen {
  /// 選ぶ範囲
  sel : @core.Range
  /// 縦の中央に寄せて光らせ直す範囲（知らせから移ったとき）
  flash : @core.Range?
}

///|
/// 知らせを出来事の関数 f の返した値で置き換え、帯へ写す描画を予約する。
fn App::notify(self : App, f : (Notices) -> Notices) -> Unit {
  let next = f(self.notices)
  if next != self.notices {
    self.notices = next
    schedule(self)
  }
}

///|
/// 知らせの文を帯へ写す。前に写した文と同じなら DOM に書かない。
fn render_notices(app : App) -> Unit {
  let text = app.notices.text()
  if text != app.notices_shown {
    app.notices_shown = text
    set_status(text)
  }
}

///|
/// 口（route）へ本文を POST する（書き込み、保存、コメントなどの操作）。返事が 2xx なら操作が通ったので、done の前に
/// 前の操作の断りを消す（どの操作が通っても消す。done が返事から新しい断りを出せば、それに置き換わる）。
fn App::post(
  self : App,
  route : @view.Route,
  body : String,
  done : (Int32, String) -> Unit,
) -> Unit {
  post_json(route, self.token, self.client, body, fn(status, text) {
    self.notify(n => n.replied(status))
    done(status, text)
  })
}

///|
/// 吹き出しを閉じた。操作の断りと選ぶ操作の断りは消す。つながりと読み込みの失敗は、直るまで状態として残す。
/// 格子に focus を戻す（閉じたボタンが消えて body に落ちないように）。
fn close_errors(app : App) -> Unit {
  app.notify(n => n.closed())
  focus_editor()
}

///|
fn load_failed(app : App, msg : String) -> Unit {
  app.notify(n => n.load_failed(msg))
}

///|
/// 値のある範囲の先に足して描く行と列の数と、描く行と列の最小の数。
let extra_rows = 200

///|
let extra_cols = 26

///|
let min_rows = 100

///|
let min_cols = 26

///|
let gutter_w = 46.0

///|
let gutter_h = 22.0

///|
/// 1 行に描く文字のベースラインの y。セルの上の端が y、高さが h、縦の揃えは塊の flags から。
fn line_baseline(flags : Int32, y : Double, h : Double) -> Double {
  line_y(@view.valign_of_flags(flags), 1, 0, y, h, @view.font_px)
}

///|
/// 折り返すセルの文字を、文字を置ける幅 avail（@view.span_avail_px。サーバーの見積もりと同じ関数）で行に分け、箱
/// （x, y, w, h）の中に縦の揃えに従って texts に積む。箱の外へは描かない。結合したセルは、結合した列と行の全部を 1 つの箱
/// として渡す。分けた行は d.wrapped に控え、幅が同じなら分け直さない。
fn push_wrapped(
  texts : Array[TextItem],
  ctx : Ctx,
  d : CellData,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  avail : Double,
) -> Unit {
  let font = font_of(d.flags)
  let align = align_of(d.flags)
  let lines = match d.wrapped {
    Some((at, lines)) if at == avail => lines
    _ => {
      let lines = @view.wrap_lines(d.text, avail, t => {
        measure_text(ctx, t, font)
      })
      d.wrapped = Some((avail, lines))
      lines
    }
  }
  let v = @view.valign_of_flags(d.flags)
  for i, line in lines {
    guard wrap_baseline(v, lines.length(), i, y, h, @view.font_px) is Some(ly) else {
      continue
    }
    texts.push({
      text: line,
      x: if align == 1 {
        x + w - @view.cell_pad
      } else if align == 2 {
        x + w / 2.0
      } else {
        x + @view.cell_pad
      },
      y: ly,
      align,
      font,
      color: d.color.unwrap_or("#1f1f1f"),
      underline: (d.flags & @view.FLAG_UNDERLINE) != 0,
      clip: Some((x, y, w, h)),
    })
  }
}

///|
/// 横の揃え（0 左、1 右、2 中央）。
fn align_of(flags : Int32) -> Int32 {
  (flags >> @view.FLAG_ALIGN_SHIFT) & 3
}

///|
/// 塊のセルの flags から、行に分けて描くか（@view.drawn_wrapped）。
fn drawn_wrapped(flags : Int32) -> Bool {
  @view.drawn_wrapped(
    wrap=(flags & @view.FLAG_WRAP) != 0,
    number=(flags & @view.FLAG_NUMBER) != 0,
  )
}

///|
fn font_of(flags : Int32) -> String {
  (if (flags & @view.FLAG_ITALIC) != 0 { "italic " } else { "" }) +
  (if (flags & @view.FLAG_BOLD) != 0 { "bold " } else { "" }) +
  "\{@view.font_px}px 'Hiragino Sans', 'Yu Gothic UI', sans-serif"
}

///|
fn field(j : Json, key : String) -> Json? {
  if j is Object(o) {
    o.get(key)
  } else {
    None
  }
}

///|
fn num(j : Json?) -> Double {
  match j {
    Some(Number(n, ..)) => n
    _ => 0.0
  }
}

///|
fn str(j : Json?) -> String? {
  match j {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn SheetView::of_shape(
  shape : @view.SheetShape,
  reach~ : @core.CellRef = { row: 0, col: 0, },
) -> SheetView {
  // 書き足せるように、値のある範囲の先にも行と列を足して描く（Excel の格子は端まで続く）。
  // 移ろうとした遠いセル（reach）があれば、その先にも同じだけ足す
  let n_rows = @cmp.minimum(
    1048576,
    @cmp.maximum(@cmp.maximum(shape.rows, reach.row + 1) + extra_rows, min_rows),
  )
  let n_cols = @cmp.minimum(
    16384,
    @cmp.maximum(@cmp.maximum(shape.cols, reach.col + 1) + extra_cols, min_cols),
  )
  let heights = shape.row_px_list(n_rows)
  let row_heights : Map[Int32, Double] = Map([])
  for p in shape.row_heights {
    row_heights[p.0] = p.1
  }
  let widths = shape.col_px_list(n_cols)
  let merges = shape.merges.map(m => {
    r0: m.start.row,
    c0: m.start.col,
    r1: m.end.row,
    c1: m.end.col,
  })
  {
    name: shape.name,
    rows: Axis::new(heights),
    cols: Axis::new(widths),
    freeze_rows: @cmp.minimum(shape.freeze.map_or(0, f => f.rows), n_rows),
    freeze_cols: @cmp.minimum(shape.freeze.map_or(0, f => f.cols), n_cols),
    freeze: shape.freeze,
    merges,
    chunk_rows: @cmp.maximum(1, shape.chunk.0),
    chunk_cols: @cmp.maximum(1, shape.chunk.1),
    cells: Map([]),
    chunks: Map([]),
    links: Map([]),
    used: Map([]),
    tick: 0,
    generation: 0,
    filter: sheet_filter_of_json(shape.filter),
    row_heights,
  }
}

///|
/// 塊の番号を 1 つの数に。列の塊は 16384 / 32 = 512 個までなので、1024 倍で重ならない。
fn chunk_key(cr : Int32, cc : Int32) -> Int32 {
  cr * 1024 + cc
}

///|
/// chunk_key の逆。
fn chunk_of_key(k : Int32) -> (Int32, Int32) {
  (k / 1024, k % 1024)
}

///|
/// 見える範囲の左から長い文字がはみ出してくるのを拾うため、左へさかのぼって見る列の数。
/// 描く側と塊を取る側で同じ幅を使う（違うと、取っていない塊の文字が描かれない）。
/// まだ取っていない塊の列は空として扱うので、届くまでの間、文字がその上へはみ出して描かれることがある。
fn SheetView::lookback(self : SheetView) -> Int32 {
  self.chunk_cols
}

///|
/// セル (r, c) のリンクの行き先。結合セルなら左上のセルのもの。塊が届いていなければ None。
fn SheetView::link(self : SheetView, r : Int32, c : Int32) -> String? {
  let (r, c) = match merge_at(self.merges, r, c) {
    Some(m) => (m.r0, m.c0)
    None => (r, c)
  }
  self.links
  .get(chunk_key(r / self.chunk_rows, c / self.chunk_cols))
  .bind(links => @view.link_at(links, { row: r, col: c, }))
}

///|
fn SheetView::cell(self : SheetView, r : Int32, c : Int32) -> CellData? {
  match self.cells.get(r) {
    Some(row) => row.get(c)
    None => None
  }
}

///|
/// 塊 (cr, cc) の範囲のセルを捨てる。
fn SheetView::clear_chunk_cells(
  self : SheetView,
  cr : Int32,
  cc : Int32,
) -> Unit {
  self.links.remove(chunk_key(cr, cc))
  let r_from = cr * self.chunk_rows
  let c_from = cc * self.chunk_cols
  for r in r_from..<(r_from + self.chunk_rows) {
    match self.cells.get(r) {
      Some(row) => {
        for c in c_from..<(c_from + self.chunk_cols) {
          row.remove(c)
        }
        if row.is_empty() {
          self.cells.remove(r)
        }
      }
      None => ()
    }
  }
}

///|
/// 持っておく塊の数の上限。シート全体を見て回ると、塊を捨てなければ画面のヒープは塊の数だけ増える
/// （619 行 × 686 列の実際のブックで 245 個、GC の後に 49MB）。縦と横に 1 往復ずつした分（その本で 57 個）は
/// 取り直さずに戻れる数にした。
let chunk_cap = 96

///|
/// 持っている塊が chunk_cap を超えたら、今の見える範囲に入っていない塊を、最後に見えたのが古いものから捨てる。
/// 取りにいっている塊（false）は捨てない。
fn SheetView::evict_chunks(self : SheetView) -> Unit {
  let extra = self.chunks.length() - chunk_cap
  if extra <= 0 {
    return
  }
  let old = []
  for k, done in self.chunks {
    let t = self.used.get(k).unwrap_or(0)
    if done && t < self.tick {
      old.push((t, k))
    }
  }
  old.sort_by((a, b) => a.0.compare(b.0))
  for i in 0..<@cmp.minimum(extra, old.length()) {
    let k = old[i].1
    let (cr, cc) = chunk_of_key(k)
    self.clear_chunk_cells(cr, cc)
    self.chunks.remove(k)
    self.used.remove(k)
  }
}

///|
/// 届いた塊を入れる。前に持っていた同じ範囲のセルは捨てる（値が消えたセルを残さない）。
fn SheetView::put_chunk(
  self : SheetView,
  cr : Int32,
  cc : Int32,
  j : Json,
) -> Unit {
  self.clear_chunk_cells(cr, cc)
  // 塊の罫線の表。xf の罫線の位置はこの表の位置で、同じ罫線のセルは同じ Sides を指す
  let borders : Array[Sides?] = match field(j, "borders") {
    Some(Array(list)) => list.map(parse_sides)
    _ => []
  }
  if field(j, "links") is Some(l) {
    self.links.set(chunk_key(cr, cc), @view.read_links(l))
  }
  @view.each_chunk_cell(j, fn(d) {
    let row = match self.cells.get(d.row) {
      Some(m) => m
      None => {
        let m = Map([])
        self.cells.set(d.row, m)
        m
      }
    }
    row.set(d.col, {
      text: d.text,
      fill: d.fill,
      color: d.color,
      flags: d.flags,
      borders: d.border.bind(i => borders.get(i).bind(x => x)),
      width: -1.0,
      wrapped: None,
    })
  })
  self.chunks.set(chunk_key(cr, cc), true)
}

///|
fn merge_at(ms : Array[Merge], r : Int32, c : Int32) -> Merge? {
  for m in ms {
    if r >= m.r0 && r <= m.r1 && c >= m.c0 && c <= m.c1 {
      return Some(m)
    }
  }
  None
}

///|
/// 描く 1 つの文字。
priv struct TextItem {
  text : String
  x : Double
  y : Double
  align : Int32
  font : String
  color : String
  /// 文字の下に線を引くか（FLAG_UNDERLINE）
  underline : Bool
  /// はみ出す分を切る範囲。None なら切らない。
  clip : (Double, Double, Double, Double)?
}

///|
/// 罫線を、止める所を飛ばしながら線分にする。
/// 縦の線は列の境目 b（列 b の左端）ごとに、行の向きにつながる所を 1 本にまとめる。横も同じ。
fn grid_segments(
  sv : SheetView,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  ox : Double,
  oy : Double,
  vsup : FixedArray[Bool],
  hsup : FixedArray[Bool],
) -> FixedArray[Double] {
  let nc = c1 - c0
  let segs : Array[Double] = []
  for b in c0..<=c1 {
    let x = ox + sv.cols.start(b)
    let mut run_from = -1
    for r in r0..<=r1 {
      let on = r < r1 && !vsup[(r - r0) * (nc + 1) + (b - c0)]
      if on && run_from < 0 {
        run_from = r
      } else if !on && run_from >= 0 {
        segs.push(x)
        segs.push(oy + sv.rows.start(run_from))
        segs.push(x)
        segs.push(oy + sv.rows.start(r))
        run_from = -1
      }
    }
  }
  for b in r0..<=r1 {
    let y = oy + sv.rows.start(b)
    let mut run_from = -1
    for c in c0..<=c1 {
      let on = c < c1 && !hsup[(b - r0) * nc + (c - c0)]
      if on && run_from < 0 {
        run_from = c
      } else if !on && run_from >= 0 {
        segs.push(ox + sv.cols.start(run_from))
        segs.push(y)
        segs.push(ox + sv.cols.start(c))
        segs.push(y)
        run_from = -1
      }
    }
  }
  FixedArray::from_array(segs)
}

///|
/// 行 [r0, r1) と列 [c0, c1) を、画面の (ox, oy) を原点にした位置へ描く。
/// ox と oy は、その範囲の軸の 0 の位置が画面のどこに来るか。
/// 文字は列 [cmin, limit) の中ではみ出す（固定した列とスクロールする列の間ではみ出さない）。
fn draw_block(
  ctx : Ctx,
  sv : SheetView,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  ox : Double,
  oy : Double,
  clip : (Double, Double, Double, Double),
  cmin : Int32,
  limit : Int32,
) -> Unit {
  if r0 >= r1 || c0 >= c1 {
    return
  }
  let (cx, cy, cw, ch) = clip
  clip_begin(ctx, cx, cy, cw, ch)
  fill_rect(ctx, cx, cy, cw, ch, "#ffffff")
  let nc = c1 - c0
  let vsup = FixedArray::make((r1 - r0) * (nc + 1), false)
  let hsup = FixedArray::make((r1 - r0 + 1) * nc, false)
  let ms = sv.merges.filter(fn(m) {
    m.r1 >= r0 && m.r0 < r1 && m.c1 >= c0 && m.c0 < c1
  })
  // 塗り。結合の中のセルは、結合ごとに後で塗る
  for r in r0..<r1 {
    let h = sv.rows.size(r)
    guard h > 0.0 && sv.cells.get(r) is Some(row) else { continue }
    let y = oy + sv.rows.start(r)
    for c in c0..<c1 {
      match row.get(c) {
        Some({ fill: Some(f), .. }) =>
          if ms.is_empty() || merge_at(ms, r, c) is None {
            fill_rect(ctx, ox + sv.cols.start(c), y, sv.cols.size(c), h, f)
            // 塗ったセルの四辺の罫線は描かない（Excel と同じ。続いた塗りがガントの 1 本の棒に見える）
            vsup[(r - r0) * (nc + 1) + (c - c0)] = true
            vsup[(r - r0) * (nc + 1) + (c - c0 + 1)] = true
            hsup[(r - r0) * nc + (c - c0)] = true
            hsup[(r - r0 + 1) * nc + (c - c0)] = true
          }
        _ => ()
      }
    }
  }
  let texts : Array[TextItem] = []
  for m in ms {
    let x = ox + sv.cols.start(m.c0)
    let y = oy + sv.rows.start(m.r0)
    let w = sv.cols.start(m.c1 + 1) - sv.cols.start(m.c0)
    let h = sv.rows.start(m.r1 + 1) - sv.rows.start(m.r0)
    for r in @cmp.maximum(m.r0, r0)..<=@cmp.minimum(m.r1, r1 - 1) {
      for b in @cmp.maximum(m.c0 + 1, c0)..<=@cmp.minimum(m.c1, c1) {
        vsup[(r - r0) * (nc + 1) + (b - c0)] = true
      }
    }
    for b in @cmp.maximum(m.r0 + 1, r0)..<=@cmp.minimum(m.r1, r1) {
      for c in @cmp.maximum(m.c0, c0)..<=@cmp.minimum(m.c1, c1 - 1) {
        hsup[(b - r0) * nc + (c - c0)] = true
      }
    }
    match sv.cell(m.r0, m.c0) {
      Some(d) => {
        match d.fill {
          Some(f) => fill_rect(ctx, x, y, w, h, f)
          None => ()
        }
        if d.text != "" && w > 0.0 && h > 0.0 {
          if drawn_wrapped(d.flags) {
            // 折り返す結合は、結合した見える列の幅の和で行に分ける
            let avail = @view.span_avail_px(m.c0, m.c1, k => sv.cols.size(k))
            push_wrapped(texts, ctx, d, x, y, w, h, avail)
            continue
          }
          let align = align_of(d.flags)
          texts.push({
            text: d.text,
            x: if align == 1 {
              x + w - @view.cell_pad
            } else if align == 2 {
              x + w / 2.0
            } else {
              x + @view.cell_pad
            },
            y: line_baseline(d.flags, y, h),
            align,
            font: font_of(d.flags),
            color: d.color.unwrap_or("#1f1f1f"),
            underline: (d.flags & @view.FLAG_UNDERLINE) != 0,
            clip: Some((x, y, w, h)),
          })
        }
      }
      None => ()
    }
  }
  // 文字。左にある長い文字が見える範囲へはみ出してくるので、1 つ前の塊の幅だけ左から見る
  let scan_from = @cmp.maximum(cmin, c0 - sv.lookback())
  for r in r0..<r1 {
    let h = sv.rows.size(r)
    guard h > 0.0 && sv.cells.get(r) is Some(row) else { continue }
    let y = oy + sv.rows.start(r)
    let occupied = fn(c : Int32) {
      (match row.get(c) {
        Some(d) => d.text != ""
        None => false
      }) ||
      (!ms.is_empty() && merge_at(ms, r, c) is Some(_))
    }
    for c in scan_from..<c1 {
      guard row.get(c) is Some(d) && d.text != "" else { continue }
      let w = sv.cols.size(c)
      if w <= 0.0 || (!ms.is_empty() && merge_at(ms, r, c) is Some(_)) {
        continue
      }
      let font = font_of(d.flags)
      if d.width < 0.0 {
        d.width = measure_text(ctx, d.text, font)
      }
      let x = ox + sv.cols.start(c)
      let avail = @view.span_avail_px(c, c, k => sv.cols.size(k))
      let align = align_of(d.flags)
      let color = d.color.unwrap_or("#1f1f1f")
      // 折り返すセルは、列の幅で行に分けて描き、隣へはみ出さない
      if drawn_wrapped(d.flags) {
        if c >= c0 {
          push_wrapped(texts, ctx, d, x, y, w, h, avail)
        }
        continue
      }
      if (d.flags & @view.FLAG_NUMBER) != 0 && d.width > avail {
        // 数は切らずに # で埋める（Excel と同じ）
        if c >= c0 {
          let n = (avail / measure_text(ctx, "#", font)).to_int()
          texts.push({
            text: "#".repeat(@cmp.maximum(n, 1)),
            x: x + @view.cell_pad,
            y: line_baseline(d.flags, y, h),
            align: 0,
            font,
            color,
            underline: (d.flags & @view.FLAG_UNDERLINE) != 0,
            clip: Some((x, y, w, h)),
          })
        }
      } else if align == 0 && d.width > avail {
        let end = overflow_end(
          c,
          d.width + 2.0 * @view.cell_pad,
          sv.cols,
          occupied,
          limit,
        )
        if end < c0 {
          continue
        }
        for b in @cmp.maximum(c + 1, c0)..<=@cmp.minimum(end, c1) {
          vsup[(r - r0) * (nc + 1) + (b - c0)] = true
        }
        let span = sv.cols.start(end + 1) - sv.cols.start(c)
        texts.push({
          text: d.text,
          x: x + @view.cell_pad,
          y: line_baseline(d.flags, y, h),
          align: 0,
          font,
          color,
          underline: (d.flags & @view.FLAG_UNDERLINE) != 0,
          clip: if d.width + 2.0 * @view.cell_pad > span {
            Some((x, y, span, h))
          } else {
            None
          },
        })
      } else if c >= c0 {
        texts.push({
          text: d.text,
          x: if align == 1 {
            x + w - @view.cell_pad
          } else if align == 2 {
            x + w / 2.0
          } else {
            x + @view.cell_pad
          },
          y: line_baseline(d.flags, y, h),
          align,
          font,
          color,
          underline: (d.flags & @view.FLAG_UNDERLINE) != 0,
          clip: if d.width > avail {
            Some((x, y, w, h))
          } else {
            None
          },
        })
      }
    }
  }
  stroke_segments(
    ctx,
    grid_segments(sv, r0, r1, c0, c1, ox, oy, vsup, hsup),
    "#e1e1e1",
  )
  // セルの罫線は格子の線の上に描く
  let lines = border_segments(
    sv.rows,
    sv.cols,
    ms,
    p => sv.cell(p.row, p.col).bind(d => d.borders),
    r0,
    r1,
    c0,
    c1,
    ox,
    oy,
  )
  for line, segs in lines {
    stroke_border(
      ctx,
      FixedArray::from_array(segs),
      line.color,
      line.weight,
      line.dash,
    )
  }
  for t in texts {
    let (kx, ky, kw, kh) = t.clip.unwrap_or((0.0, 0.0, 0.0, 0.0))
    draw_text(
      ctx,
      t.text,
      t.x,
      t.y,
      t.align,
      t.font,
      t.color,
      t.underline,
      t.clip is Some(_),
      kx,
      ky,
      kw,
      kh,
    )
  }
  clip_end(ctx)
}

///|
fn draw(app : App, sv : SheetView) -> Unit {
  let ctx = app.ctx
  let t0 = now()
  let size = fit_canvas(ctx)
  let (vw, vh) = (size[0], size[1])
  let pos = scroll_pos()
  let (sx, sy) = (pos[0], pos[1])
  let fw = sv.cols.start(sv.freeze_cols)
  let fh = sv.rows.start(sv.freeze_rows)
  let body_w = vw - gutter_w - fw
  let body_h = vh - gutter_h - fh
  let (r0, r1) = sv.rows.visible(sv.freeze_rows, sy, body_h)
  let (c0, c1) = sv.cols.visible(sv.freeze_cols, sx, body_w)
  request_chunks(app, sv, r0, r1, c0, c1)
  // スクロールする部分の原点。固定した部分の直後から、スクロールした分だけ戻す。
  let bx = gutter_w - sx
  let by = gutter_h - sy
  let n_cols = sv.cols.count()
  let fc = sv.freeze_cols
  draw_block(
    ctx,
    sv,
    r0,
    r1,
    c0,
    c1,
    bx,
    by,
    (gutter_w + fw, gutter_h + fh, body_w, body_h),
    fc,
    n_cols,
  )
  draw_block(
    ctx,
    sv,
    0,
    sv.freeze_rows,
    c0,
    c1,
    bx,
    gutter_h,
    (gutter_w + fw, gutter_h, body_w, fh),
    fc,
    n_cols,
  )
  draw_block(
    ctx,
    sv,
    r0,
    r1,
    0,
    fc,
    gutter_w,
    by,
    (gutter_w, gutter_h + fh, fw, body_h),
    0,
    fc,
  )
  draw_block(
    ctx,
    sv,
    0,
    sv.freeze_rows,
    0,
    fc,
    gutter_w,
    gutter_h,
    (gutter_w, gutter_h, fw, fh),
    0,
    fc,
  )
  // 行と列の見出し
  fill_rect(ctx, 0.0, 0.0, vw, gutter_h, "#f3f3f3")
  fill_rect(ctx, 0.0, 0.0, gutter_w, vh, "#f3f3f3")
  let head_font = font_of(0)
  let col_heads = fn(c_from : Int32, c_to : Int32, ox : Double) {
    for c in c_from..<c_to {
      let w = sv.cols.size(c)
      if hidden_run_start(sv.cols, c) {
        // 隠れた列の並びの始まりに、見出しの境を太く描く（Excel と同じく、隠れていることを見せる印）
        fill_rect(
          ctx,
          ox + sv.cols.start(c) + hidden_mark_offset(c),
          3.0,
          3.0,
          gutter_h - 6.0,
          hidden_mark_color,
        )
      }
      if w > 0.0 {
        draw_text(
          ctx,
          @core.col_to_letters(c),
          ox + sv.cols.start(c) + w / 2.0,
          gutter_h - 6.0,
          2,
          head_font,
          "#555555",
          false,
          false,
          0.0,
          0.0,
          0.0,
          0.0,
        )
      }
    }
  }
  let row_heads = fn(r_from : Int32, r_to : Int32, oy : Double) {
    for r in r_from..<r_to {
      let h = sv.rows.size(r)
      if hidden_run_start(sv.rows, r) {
        fill_rect(
          ctx,
          3.0,
          oy + sv.rows.start(r) + hidden_mark_offset(r),
          gutter_w - 6.0,
          3.0,
          hidden_mark_color,
        )
      }
      if h > 0.0 {
        draw_text(
          ctx,
          (r + 1).to_string(),
          gutter_w - @view.cell_pad - 2.0,
          oy + sv.rows.start(r) + h - 5.0,
          1,
          head_font,
          "#555555",
          false,
          false,
          0.0,
          0.0,
          0.0,
          0.0,
        )
      }
    }
  }
  clip_begin(ctx, gutter_w + fw, 0.0, body_w, gutter_h)
  col_heads(c0, c1, bx)
  clip_end(ctx)
  clip_begin(ctx, 0.0, gutter_h + fh, gutter_w, body_h)
  row_heads(r0, r1, by)
  clip_end(ctx)
  col_heads(0, fc, gutter_w)
  row_heads(0, sv.freeze_rows, gutter_h)
  // 見出しの下と右の線、固定の境目
  stroke_segments(
    ctx,
    FixedArray::from_array([
      0.0, gutter_h, vw, gutter_h, gutter_w, 0.0, gutter_w, vh,
    ]),
    "#c8c8c8",
  )
  if fw > 0.0 || fh > 0.0 {
    stroke_segments(
      ctx,
      FixedArray::from_array([
        gutter_w + fw,
        0.0,
        gutter_w + fw,
        vh,
        0.0,
        gutter_h + fh,
        vw,
        gutter_h + fh,
      ]),
      "#9e9e9e",
    )
  }
  draw_comment_marks(app, sv, vw, vh)
  draw_selection(app, sv, vw, vh)
  draw_flashes(app, sv, vw, vh)
  let refs = editing_refs(app)
  draw_ref_frames(app, sv, refs, vw, vh)
  paint_ref_text(refs)
  paint_suggest(app)
  draw_clip_mark(app, sv, vw, vh)
  draw_fill_mark(app, sv, vw, vh)
  draw_filter_buttons(app, sv, vw, vh)
  // コメントの丸、メモの三角、リンクの三角は選択の枠の上に描く（1 セルを選んでいると、枠が角の印を覆うため）
  draw_comment_corners(app, sv, vw, vh)
  draw_note_corners(app, sv, vw, vh)
  draw_link_corners(app, sv, vw, vh)
  render_note(app, sv, vw, vh)
  render_link(app, sv, vw, vh)
  render_compose_anchor(app, sv, vw, vh)
  render_band(app)
  report("draw", now() - t0)
}

///|
/// 見える範囲（固定した行と列、左からはみ出してくる文字の分、少し先の行）の塊のうち、
/// まだ取っていないものを取りにいく。
fn request_chunks(
  app : App,
  sv : SheetView,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
) -> Unit {
  let n_rows = sv.rows.count()
  let n_cols = sv.cols.count()
  let rr = [
    (0, sv.freeze_rows),
    (
      @cmp.maximum(sv.freeze_rows, r0 - sv.chunk_rows / 4),
      @cmp.minimum(n_rows, r1 + sv.chunk_rows / 2),
    ),
  ]
  // (列の範囲, draw の draw_block に渡す cmin)。左からはみ出してくる文字の分は chunks_for が広げる
  let cr = [
    (0, sv.freeze_cols, 0),
    (@cmp.maximum(sv.freeze_cols, c0), @cmp.minimum(n_cols, c1), sv.freeze_cols),
  ]
  let want = []
  for a in rr {
    for b in cr {
      want.append(chunks_for(sv, a.0, a.1, b.0, b.1, b.2))
    }
  }
  sv.tick += 1
  for k in want {
    sv.used.set(chunk_key(k.0, k.1), sv.tick)
  }
  // 取りにいっている間は捨てない。列の幅を合わせる処理（resize.mbt）は、持っている塊と取った塊を合わせて測るので、
  // 取り終えるまでの描画で、持っていた塊を捨てると測り損なう
  if app.open.in_flight == 0 {
    sv.evict_chunks()
  }
  for k in want {
    if !sv.chunks.contains(chunk_key(k.0, k.1)) {
      fetch_chunk(app, sv, k, fn(_) { () })
    }
  }
}

///|
/// 行 [r0, r1) と列 [c0, c1) を描くのに要る塊。列は左からはみ出してくる文字の分（lookback）を左へ広げ、cmin より
/// 左へは広げない。cmin は、同じ範囲を描く draw_block に渡す cmin（文字がはみ出してよい左端）と同じ値を渡す。
/// 範囲にかかる結合の左上のセルは別の塊にあることがあるので、その塊も入れる。
/// 画面（request_chunks）と撮影のページ（shot.mbt）が通る。
fn chunks_for(
  sv : SheetView,
  r0 : Int32,
  r1 : Int32,
  c0 : Int32,
  c1 : Int32,
  cmin : Int32,
) -> Array[(Int32, Int32)] {
  if r0 >= r1 || c0 >= c1 {
    return []
  }
  let from_c = @cmp.minimum(c0, @cmp.maximum(cmin, c0 - sv.lookback()))
  let want = chunks_in_view(r0, r1, from_c, c1, sv.chunk_rows, sv.chunk_cols)
  for m in sv.merges {
    if m.r1 >= r0 && m.r0 < r1 && m.c1 >= c0 && m.c0 < c1 {
      let k = (m.r0 / sv.chunk_rows, m.c0 / sv.chunk_cols)
      if !want.contains(k) {
        want.push(k)
      }
    }
  }
  want
}

///|
/// 塊 k を取りにいく。届いたら入れて描き直し、done(true) を呼ぶ。取れなかったときと、届く前に塊を捨てたときは done(false)。
fn fetch_chunk(
  app : App,
  sv : SheetView,
  k : (Int32, Int32),
  done : (Bool) -> Unit,
) -> Unit {
  sv.chunks.set(chunk_key(k.0, k.1), false)
  app.open.in_flight += 1
  let generation = sv.generation
  fetch_text(
    @view.Route::Cells,
    [("name", sv.name), ("r", k.0.to_string()), ("c", k.1.to_string())],
    app.token,
    fn(status, body) {
      app.open.in_flight -= 1
      defer done(sv.chunks.get(chunk_key(k.0, k.1)) is Some(true))
      guard app.sheet is Some(cur) &&
        physical_equal(cur, sv) &&
        sv.generation == generation else {
        return
      }
      // 取れなかった塊は false のまま残し、つなぎ直したとき（listen_events）にまとめて取り直す
      if status != 200 {
        load_failed(
          app,
          "セルを読めない（\{status}）。xcel-serve を起動し直すと、つなぎ直したときに取り直す",
        )
        return
      }
      let j = @json.parse(body) catch {
        _ => {
          load_failed(
            app, "セルの JSON を読めない。xcel-serve と画面を同じ版でビルドし直す",
          )
          return
        }
      }
      sv.put_chunk(k.0, k.1, j)
      if app.open.in_flight == 0 && !app.open.measured {
        app.open.measured = true
        report("cells_ready_ms", now() - app.open.opened_at)
      }
      schedule(app)
    },
  )
}

///|
/// 今のシートの塊を捨て、見える範囲を取り直す。持っているセルは届くまで描き続ける。
fn refetch_chunks(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  sv.generation += 1
  // 見えていない塊のセルは、取り直すまで描かないので捨てる（残すと、塊の印が無いので evict_chunks が捨てられない）
  for k, _ in sv.chunks {
    if sv.used.get(k).unwrap_or(0) < sv.tick {
      let (cr, cc) = chunk_of_key(k)
      sv.clear_chunk_cells(cr, cc)
    }
  }
  sv.chunks.clear()
  sv.used.clear()
  schedule(app)
}

///|
fn schedule(app : App) -> Unit {
  if !app.frame_pending {
    app.frame_pending = true
    request_frame(fn() {
      app.frame_pending = false
      render_notices(app)
      match app.sheet {
        Some(sv) => draw(app, sv)
        None => ()
      }
    })
  }
}

///|
/// 番地の欄に、今の形の結合で広げた選んだ範囲の番地を出し、帯の結合と解除を押せるかを合わせる。
fn show_range_address(app : App) -> Unit {
  guard app.sheet is Some(sv) else { return }
  set_address(sheet_address(sv, app.range(sv)))
  // 結合が変わると、同じ選択でも結合と解除を押せるかが変わる
  render_merge(app)
}

///|
/// 開いているシートの形を取り直す。name が今のシートでなければ何もしない（SheetOpen::begin_reload）。
/// 作り直した SheetView は塊を持たないので、次に描くときに見える塊を取り直す。
/// スクロールと編集はそのまま残す。選んでいる範囲は番地を残し、格子はその範囲と打つ先まで覆う。丸ごと選んだ行と列は
/// 新しい格子の端に付いていく（Selection::needs と reshaped）。after は形を入れた後、番地の欄を出し直す前に呼ぶ。
/// 書いたセルで値のある範囲が広がり、格子の端が近づいたとき、行と列の編集の後、つなぎ直した後に使う。
fn reload_layout(
  app : App,
  name : String,
  after? : (App, SheetView) -> Unit,
) -> Unit {
  // 送ったときのシートを返事の後に今のシートと比べずに呼ぶ所（断られた送りの後など）があるので、ここで確かめる
  guard app.open.begin_reload(name, app.tabs.tab) is Some(mark) else { return }
  fetch_text(@view.Route::Sheet, [("name", name)], app.token, fn(status, body) {
    // 取っている間にほかのシートを開いたか、名前が変わったか、後からもう一度取り直していたら捨てる
    guard app.open.reload_landed(mark, app.tabs.tab) else { return }
    // 形が取れなくても、今の格子のまま中身だけは取り直す。番地の欄も今の形で出し直す
    let keep_grid = () => {
      refetch_chunks(app)
      show_range_address(app)
    }
    // 断りの状態（シートが消えた、など）は帯に出さない
    if status != 200 {
      keep_grid()
      return
    }
    let shape = match read_shape(body) {
      Ok(shape) => shape
      // 200 で読めないのは版の食い違い。形が読めるか、つなぎ直すまで帯に残す
      Err(m) => {
        load_failed(app, m)
        keep_grid()
        return
      }
    }
    app.notify(n => n.loaded())
    // 選んでいる範囲が格子の外を指さないよう、格子はその範囲まで覆い、丸ごと選んだ行と列は新しい端に付いていく
    let old = app.sheet
    let need = match old {
      Some(o) => app.sel.needs(o.merges, o.rows.count(), o.cols.count())
      None => { row: 0, col: 0, }
    }
    let reach = app.reach_of(name)
    let sv = SheetView::of_shape(shape, reach={
      row: @cmp.maximum(reach.row, need.row),
      col: @cmp.maximum(reach.col, need.col),
    })
    if old is Some(o) {
      app.sel = app.sel.reshaped(
        o.merges,
        o.rows.count(),
        o.cols.count(),
        sv.rows.count(),
        sv.cols.count(),
      )
    }
    app.sheet = Some(sv)
    set_spacer(gutter_w + sv.cols.total(), gutter_h + sv.rows.total())
    if after is Some(f) {
      f(app, sv)
    }
    // 選んだ範囲は結合に掛かれば結合の全体まで広げるので、番地の欄は取り直した形の結合で出し直す
    // （行の編集の後に前の結合で出すと、ずれる前の結合の位置まで広がる）
    show_range_address(app)
    schedule(app)
  })
}

///|
/// サーバーを起動し直した後の形に、選んだ範囲を合わせる。保存していない行の編集は消えているので、どこへずれたかは
/// 分からない。番地はそのままにしてシートの中へ収め、数式バーをそのセルの今の中身で出し直す（番地の欄は reload_layout が出す）。
/// スクロールはしない（つなぎ直しは人の操作でないので、見ている所を動かさない）。
fn refit_selection(app : App, sv : SheetView) -> Unit {
  app.sel = app.sel.clamp(sv.rows.count(), sv.cols.count())
  if !app.is_editing() {
    load_input(app)
  }
}

///|
/// シートを開くのに失敗した。帯に msg を出し、タブと URL を表示しているシートに戻す（Tabs::open_failed）。
fn open_failed(app : App, msg : String) -> Unit {
  app.select_after_open = None
  let shown = app.sheet.map(sv => sv.name)
  app.tabs.open_failed(shown)
  show_tabs(app)
  if shown is Some(name) {
    set_hash_param("s", name)
  }
  load_failed(app, msg)
}

///|
/// タブの i 番目のシートを開く。
fn open_sheet(app : App, i : Int32) -> Unit {
  guard app.tabs.names.get(i) is Some(name) else { return }
  // タブで開くときは、前に頼んだ「開いた後に選ぶ範囲」を使わない（開き直す前に別のシートのコメントを開いていた場合）
  app.tabs.tab = name
  show_tabs(app)
  set_hash_param("s", name)
  let t0 = now()
  app.open.seq += 1
  forget_notes(app)
  let seq = app.open.seq
  fetch_text(@view.Route::Sheet, [("name", name)], app.token, fn(status, body) {
    // 続けてタブを押したとき、先に押したシートの返事が後から届いても描かない
    if seq != app.open.seq {
      return
    }
    if status != 200 {
      open_failed(
        app,
        "シートを読めない（\{status}）。xcel-serve が動いているかを確かめて、タブを押し直す",
      )
      return
    }
    let shape = match read_shape(body) {
      Ok(shape) => shape
      Err(m) => {
        open_failed(app, m)
        return
      }
    }
    app.notify(n => n.loaded())
    let first = app.sheet is None
    // 開いた後に選ぶ範囲が値のある範囲の先でも、格子をそこまで描く
    if app.select_after_open is Some({ sel, .. }) {
      stretch_reach(app, name, sel.end)
    }
    let sv = SheetView::of_shape(shape, reach=app.reach_of(name))
    report("layout_ms", now() - t0)
    report("layout_bytes", body.length().to_double())
    app.sheet = Some(sv)
    app.open.opened_at = t0
    app.open.measured = false
    set_spacer(gutter_w + sv.cols.total(), gutter_h + sv.rows.total())
    scroll_to_origin()
    // シートを開き直したら、選ぶのは左上から（元に戻すの列はブック全体なので残す）
    // 開く前の編集は取り消す。中身を待っていた編集（edit_when_ready）も捨てる。
    // 残すと、届いた中身と打った文字を、開いたシートのセルの編集として受けてしまう
    // 衝突の札も消す（開いたシートのセルの札ではない）
    if app.typing() is Some({ clash: Some(_), .. }) {
      show_clash(None)
    }
    app.edit = app.edit.sheet_opened()
    set_input_text("")
    match app.select_after_open {
      Some(a) => {
        app.select_after_open = None
        select_in_grid(app, sv, a.sel)
        // 知らせから移った先は、縦の中央に寄せて光らせ直す（go_to_flash の続き）
        if a.flash is Some(r) {
          center_cell(app, sv, r.start)
          reflash(app, sv.name, r)
        }
      }
      None => select_cell(app, { row: 0, col: 0, })
    }
    // 知らせの文は今のシートで「S!」を省くので、開いたシートで作り直す
    render_notice(app)
    // 開いた検索の面の数を、開いたシートで数え直す
    refresh_find(app)
    // 最初に開いたときだけ格子に focus を置く。タブをキーで切り替えたときは、タブに focus を残す
    if first {
      focus_editor()
    }
    draw(app, sv)
    report("first_paint_ms", now() - t0)
  })
}

///|
fn main {
  // 撮影のページ（xcel shot）は、格子を 1 回描いて返すだけの別の入口
  if page_path() == @view.shot_page_path {
    shot_main()
    return
  }
  let app : App = {
    token: hash_param("k"),
    ctx: canvas_ctx(),
    book: Book::new(),
    tabs: Tabs::new(),
    sheet: None,
    open: SheetOpen::new(),
    frame_pending: false,
    notices: Notices::new(),
    notices_shown: "",
    client: new_client_id(),
    version: 0,
    layout: @view.RowsLayout::start(),
    sel: Selection::at([], { row: 0, col: 0, }),
    edit: Edit::new(),
    checks: Checks::new(),
    gesture: Free,
    cell: CellLoad::new(),
    writes: Idle,
    edge_wait: None,
    history: { undo: [], redo: [], },
    band_shown: None,
    flash: { flashes: [], notices: [], },
    agent: AgentPanel::new(),
    note: { hover: None, drawn: "", },
    link: LinkCard::new(),
    select_all_asking: false,
    comments: CommentPanel::new(),
    side: Closed,
    select_after_open: None,
    reach: Map([]),
    clip: None,
    popup: Closed,
    filter_presses: 0,
    clip_seq: 0,
    find: FindState::new(),
  }
  fetch_text(@view.Route::Book, [], app.token, fn(status, body) {
    if status != 200 {
      load_failed(
        app,
        "ブックを読めない（\{status}）。xcel-serve を起動したときに表示された URL で開き直す",
      )
      return
    }
    let r = match read_book(body) {
      Ok(r) => r
      Err(m) => {
        load_failed(app, m)
        return
      }
    }
    app.book.take(r)
    set_file_name(app.book.file)
    take_version(app, r.version)
    take_saved(app, r.saved_version)
    setup_save_button(fn() { save_book(app) })
    setup_notice(fn() { notice_go(app) }, fn() { notice_close(app) })
    setup_status(fn() { close_errors(app) })
    setup_agent_panel(fn(kind, i, j) { agent_action(app, kind, i, j) })
    // 帯のボタンの件数
    agent_writes_event(app, Some(r.agent_writes))
    take_sheet_list(app, r.sheets)
    if app.tabs.names.is_empty() {
      load_failed(
        app, "表示できるシートが無い。Excel でシートを再表示してから開き直す",
      )
      return
    }
    on_scroll_and_resize(fn() { schedule(app) }, fn(delta) {
      keep_cursor(app, delta)
    })
    setup_editing(
      fn(key, shift, cmd, alt, from_bar) {
        on_key(app, key, shift, cmd, alt, from_bar)
      },
      fn(from_bar) { on_input(app, from_bar) },
      fn(x, y, code) {
        match PointerKind::of_code(code) {
          Some(kind) => on_pointer(app, x, y, kind)
          None => ()
        }
      },
      fn(x, y, w, h) { drag_tick(app, x, y, w, h) },
      fn() { app.is_editing() },
      app.link.mac,
    )
    setup_suggest(fn(k) { accept_suggest(app, k) }, fn() {
      if app.is_editing() {
        schedule(app)
      }
    })
    listen_events(
      @view.Route::Events.url([("k", app.token)]),
      FixedArray::from_array(@view.sse_events.map(e => e.name())),
      fn(name, data) {
        guard @view.SseEvent::parse(name) is Some(event) else { return }
        match event {
          CommentChanged =>
            match read_comment_reply(data) {
              Some(c) => take_comment(app, c)
              None => ()
            }
          // 保存は版を変えない。印を消すだけ（この画面の保存も、エージェントの xcel save も届く）
          Saved => {
            let read = @view.SavedEvent::of_json(@json.parse(data)) catch {
              _ => Err("JSON でない")
            }
            match read {
              Ok(e) => take_saved(app, e.saved_version)
              // 保存した版を /api/book から取り直す。それも読めなければ、reload_version が帯で知らせる
              Err(_) => reload_version(app)
            }
          }
          // ブックの名前が変わった。版は変わらない。帯の題とタブの題を直す（トークンと URL は変わらない）
          Renamed => {
            let read = @view.RenamedEvent::of_json(@json.parse(data)) catch {
              _ => Err("JSON でない")
            }
            match read {
              Ok(r) => take_renamed(app, r)
              // 名前を /api/book から取り直す。それも読めなければ、reload_version が帯で知らせる
              Err(_) => reload_version(app)
            }
          }
          // ほかの画面で「一覧を空にする」を押した。版は変わらない
          AgentSeen => {
            agent_writes_event(app, Some(0))
            agent_changes_cleared(app)
          }
          Changed(kind) => {
            let read = @view.ChangeEvent::of_json(kind, @json.parse(data)) catch {
              _ => Err("data が JSON でない")
            }
            match read {
              Ok(e) => on_change_event(app, e)
              Err(m) => unread_change_event(app, kind, m)
            }
          }
        }
      },
      fn(connected) {
        if connected {
          // 切れている間の変更と、取れなかった塊を拾うため、つなぎ直したら取り直す（最初につないだときは取り直さない）
          let (notices, rejoin) = app.notices.rejoined()
          app.notify(_ => notices)
          if rejoin is Resumed {
            reload_all(app)
          }
        } else {
          app.notify(n => n.lost())
        }
        render_comments(app, "")
      },
    )
    setup_comment_panel(fn(kind, arg) { comment_action(app, kind, arg) })
    setup_panel_resize()
    setup_sheet_add(fn() { add_sheet(app) })
    setup_clipboard(fn(cut) { copy_selection(app, cut) }, fn(html, text) {
      paste_clipboard(app, html, text)
    })
    setup_format_bar(
      Json::array(
        fill_swatches.map(s => {
          Json::array([Json::string(s.0), Json::string(s.1)])
        }),
      ).stringify(),
      border_menu_json(),
      num_fmt_menu_json(),
      fn(kind, arg) { format_action(app, kind, arg) },
    )
    setup_find(fn(kind, arg) { on_find_event(app, kind, arg) })
    setup_filter_menu(fn(kind, arg) { on_filter_event(app, kind, arg) })
    setup_context_menu(
      fn(x, y, cx, cy) { on_context(app, x, y, cx, cy) },
      fn(act) { on_menu_item(app, act) },
      fn() { app.popup = app.popup.line_dismissed() },
    )
    load_comments(app)
    // URL の指定、ブックで選ばれていたシート（activeTab）、先頭の順に開く
    let start = match app.tabs.names.search(hash_param("s")) {
      Some(i) => i
      None => r.active.bind(a => app.tabs.names.search(a)).unwrap_or(0)
    }
    open_sheet(app, start)
  })
}

///|
/// 範囲を動かした（event: move。この画面の ⌘X の貼り付けも、ほかからの xcel move も届く）。
/// 開いているシートが元か先なら、結合と規則の範囲も動くので形から取り直す。ほかのシートでも、元を指す式が書き換わって
/// 値が変わりうるので塊を取り直す。動いたコメントは読み直す。
/// 元に戻すの履歴の番地はずらさない。ずらすには、移動の決まり（元と先の重なり、上書きで消えるセル、restore）を
/// 画面にも写すことになり、サーバーと 2 か所で同じ決まりを持つため。ほかで動いたセルを指す歩は、戻すときにサーバーが
/// expect で外れを見つけて飛ばす。編集中のセルも同じ番地のまま書く（ほかからの set と同じ扱い）。
fn on_move(
  app : App,
  sheet : String,
  to_sheet : String,
  comments_moved : Array[String],
) -> Unit {
  if !comments_moved.is_empty() {
    load_comments(app)
  }
  if !app.is_editing() {
    load_input(app)
  }
  match app.sheet {
    Some(sv) if sheet == sv.name || to_sheet == sv.name =>
      reload_layout(app, sv.name)
    _ => refetch_chunks(app)
  }
}

///|
/// ほかから行か列を挿入か削除した（event: rows。edit の axis が rows か cols）。開いているシートなら、形と塊を取り直し、
/// 選んだセルと元に戻すの履歴の番地をずらす。どのシートでも、コメントの範囲はサーバーがずらすので読み直す。
/// 塊は refetch_chunks でなく形から取り直す（ずれた行のセルが、届くまで古い位置に残らないように）。
fn on_rows(app : App, r : @view.LinesReply) -> Unit {
  let sheet = r.sheet
  let edit = r.edit
  // 番地がずれたので、札のメモを捨てる。打つ先のメモは下の load_input が取り直す
  forget_notes(app)
  let dropped = app.history.shift_lines(sheet, edit)
  if dropped_steps_text(dropped) is Some(text) {
    app.notify(n => n.refused(text))
  }
  // コメントの範囲はサーバーがずらし（消えたものは消し）、ファイルに書いてから流すので、読み直す
  load_comments(app)
  match app.sheet {
    Some(sv) if sv.name == sheet => {
      // セルの挿入と削除（帯の編集）は、シートの行と列の数を変えない
      let delta = match edit {
        _ if edit.across() is Band(..) => 0
        Insert(count~, ..) => count
        Delete(count~, ..) => -count
      }
      // 編集中のセルの行か列が消えたら、書く先が無いので編集をやめる。残れば、ずれた先のセルに書く
      if app.is_editing() && edit.cell(app.sel.cursor) is None {
        end_edit(app)
      }
      let n = match edit.axis() {
        Rows => sv.rows.count()
        Cols => sv.cols.count()
      }
      // 帯の編集では、選んだ点をセルの動いた先へずらす（帯の外は動かない）。打っているセルについていく
      app.sel = if edit.across() is Whole {
        app.sel.shift_lines(edit, n + delta)
      } else {
        app.sel.shift_cells(edit)
      }
      if !app.is_editing() {
        load_input(app)
      }
      // 編集中も、番地の欄は打っているセルのずれた先を出す。出すのは形を取り直した後（reload_layout）
      reload_layout(app, sheet)
    }
    _ => ()
  }
}

///|
/// /api/sheet の返事の本文 body を読む。読めなければ、帯か開けなかった知らせに出す文。
fn read_shape(body : String) -> Result[@view.SheetShape, String] {
  let read = @view.SheetShape::of_json(@json.parse(body)) catch {
    _ => Err("JSON でない")
  }
  read.map_err(m => {
    "シートの形を読めなかった（\{m}）。xcel-serve と画面を同じ版でビルドし直す"
  })
}

///|
/// /api/book の返事の本文 body を読む。読めなければ、帯か読み込みの失敗に出す文。
fn read_book(body : String) -> Result[@view.BookReply, String] {
  let read = @view.BookReply::of_json(@json.parse(body)) catch {
    _ => Err("JSON でない")
  }
  read.map_err(m => {
    "ブックの返事を読めなかった（\{m}）。xcel-serve と画面を同じ版でビルドし直す"
  })
}

///|
/// サーバーの版を取り直す。サーバーを起動し直すと版は 0 から数え直すので、つなぎ直したら上書きする
/// （増える向きにしか直さないと、古い大きな版を base に送り続け、書き込みを断られる）。
fn reload_version(app : App) -> Unit {
  fetch_text(@view.Route::Book, [], app.token, fn(status, body) {
    if status != 200 {
      return
    }
    let r = match read_book(body) {
      Ok(r) => r
      Err(m) => {
        load_failed(app, m)
        return
      }
    }
    app.version = r.version
    // 保存した版も同じ理由で上書きする。切れている間に届かなかった event: saved もここで取り戻す
    app.book.saved_version = r.saved_version
    // 起動し直したサーバーは別のブックを開いていることがある（ファイルの名前も取り直す）
    app.book.take(r)
    set_file_name(app.book.file)
    render_format(app)
    render_save(app)
    // 版を上書きしたので、検索の面の数を取り直す（find_count は古い版の hits の数を出さず、空のまま残るため）。
    // 起動し直したサーバーは版が前と同じ数でも中身が違いうるので、鍵を捨ててから取り直す
    app.find.key = None
    refresh_find(app)
  })
}

///|
/// 書式が変わった（event: format。自分の変更も、ほかの画面や CLI の変更も届く）。開いているシートなら塊を取り直す。
/// 塗り、太字、揃え、表示の文字は塊の中にあり、値と式は変わらないので、ほかのシートの塊は取り直さない。
/// 変わった範囲（range か formatted）の塊だけでなく全部を取り直すのは、条件付き書式の塗りがほかのセルの書式に依らず、
/// 塊の数も見える範囲の分だけで、取り直しが安いため（/api/set の change と同じ扱い）。
/// 打つ先の書式（帯のボタン）も取り直す。表示の形式で日付の打ち方（数式バーの中身）が変わることがあるので、
/// 編集していなければ数式バーの中身ごと取り直し、編集の間は書式だけを取り直す（打っている文字を消さない）。
fn on_format(app : App, sheet : String) -> Unit {
  match app.sheet {
    Some(sv) if sv.name == sheet => {
      refetch_chunks(app)
      if app.is_editing() {
        load_format(app)
      } else {
        load_input(app)
      }
    }
    _ => ()
  }
}

///|
/// 行か列を隠した（event: hidden）か、オートフィルターを変えた（event: autofilter）か、結合した（event: merge）。
/// 開いているシートなら形を取り直し、隠れた行と列を詰めて描く。隠れで SUBTOTAL と AGGREGATE の値が、結合でこぼれる式の
/// 値が変わり、ほかのシートの式も読みうるので、どのシートでも見えている塊を取り直す（値の変わったセルは event に入らない）。
fn on_layout_and_values(app : App, sheet : String) -> Unit {
  match app.sheet {
    Some(sv) if sv.name == sheet =>
      // 取り直した形は塊を持たないので、描くときに塊を取り直す
      reload_layout(app, sheet)
    _ => refetch_chunks(app)
  }
}

///|
/// 行の高さか列の幅（event: size）が変わった。自分の変更も、ほかの画面や CLI の変更も届く。
/// 開いているシートなら形を取り直す。値は変わらないが、作り直した形は塊を持たないので、見える塊も取り直す。
fn on_layout_event(app : App, sheet : String) -> Unit {
  match app.sheet {
    Some(sv) if sv.name == sheet => reload_layout(app, sheet)
    _ => ()
  }
}

///|
/// 版を上げる event e を受けた。
fn on_change_event(app : App, e : @view.ChangeEvent) -> Unit {
  take_version(app, e.change.version())
  // 番地のずれる編集。今と違う並びで作った歩は、送るときに捨てる（History::pop_sendable）
  if e.change.layout() is Some(l) {
    shift_event(app, l)
  }
  // ほかの書き手が表の列の名前を変えたら、打っている式の綴りも直す
  match (e.change, e.change.cell_values()) {
    (_, Some(r)) => follow_renamed(app, r.renamed)
    (Fix(r), None) => follow_renamed(app, r.renamed)
    _ => ()
  }
  clash_on_change(app, e)
  flash_event(app, e)
  // シートの並べ替えは番地を変えないので、点線を残す（@view.Change::shifts_addresses）
  drop_clip_on_event(app, e.change.shifts_addresses())
  // 数の文を今の中身で数え直す（版が変わったので取り直す）
  refresh_find(app)
  match e.change {
    Lines(r) => on_rows(app, r)
    Move(r) => on_move(app, r.sheet, r.to_sheet, r.comments_moved)
    // 並べ替えも、行と一緒にセルとコメントが動く（move と同じく読み直す）
    Sort(r) => on_move(app, r.sheet, r.sheet, r.comments_moved)
    Format(r) => on_format(app, r.sheet)
    Sheets(r) => on_sheets(app, r)
    Size(r) => on_layout_event(app, r.sheet)
    Hidden(r) => on_layout_and_values(app, r.sheet)
    AutoFilter(r) => on_layout_and_values(app, r.sheet)
    // 固定はシートの形（/api/sheet の freeze）に入るので、形を読み直して描き直す
    Freeze(r) => on_layout_event(app, r.sheet)
    Merge(r) => on_layout_and_values(app, r.sheet)
    // xcel fix は値と書式と列の幅と行の高さを 1 つの版で、いくつかのシートにまたがって変える。塊を取り直し、
    // 打つ先のセルの中身と書式も読み直す。開いているシートの大きさを変えたら、並びも読み直す
    Fix(r) => {
      refetch_chunks(app)
      if app.sheet is Some(sv) &&
        r.fixed
        .iter()
        .any(f => f.sheet == sv.name && f.change is (Width(..) | Height(..))) {
        reload_layout(app, sv.name)
      }
      if app.is_editing() {
        load_format(app)
      } else {
        load_input(app)
      }
    }
    // 条件付き書式か入力規則が変わった。開いているシートなら、塗りが変わりうるので塊を取り直し、
    // 選んだセルの規則（▼ の選択肢）も取り直す。編集中なら、確定のときに確かめる印だけを立てる。
    // 選択肢の範囲の値が変わったときは、下の CellValues の load_input で取り直す
    Rules(r) =>
      if app.sheet is Some(sv) && r.sheet == sv.name {
        refetch_chunks(app)
        if app.is_editing() {
          app.cell.rules_changed()
        } else {
          load_input(app)
        }
      }
    // 値の書き込み（set と置き換え）。中身は @view.Change::cell_values で読む
    CellValues(_) | Replace(_) => {
      guard e.change.cell_values() is Some(r) else { return }
      if !app.is_editing() {
        load_input(app)
      }
      // どのシートのセルが変わっても、今のシートの塊を全部取り直す。条件付き書式の塗りは、
      // 別のシートのセルを読む式でも変わるので、変わったセルの一覧からは決められない。
      match app.sheet {
        Some(sv) if outgrows(
            sv.rows.count(),
            sv.cols.count(),
            changed_cells(r, sv.name),
          ) => reload_layout(app, sv.name)
        _ => refetch_chunks(app)
      }
    }
  }
}

///|
/// 版を上げる event（種類 kind）の data を読めなかった（m は読めなかった訳）。何が変わったか分からないので、つなぎ直したときと
/// 同じく全部を取り直す（reload_all）。番地のずれる編集なら、元に戻すの履歴の番地をずらせないので捨てる。
fn unread_change_event(app : App, kind : @view.ChangeKind, m : String) -> Unit {
  // 読めないので中身で決められない。種類が番地をずらしうるなら捨てる
  let shifts = kind.shifts_addresses()
  drop_clip_on_event(app, shifts)
  if shifts {
    app.history.undo.clear()
    app.history.redo.clear()
  }
  let dropped = if shifts { "元に戻すの履歴を消した。" } else { "" }
  app.notify(n => {
    n.refused(
      "ほかの書き手の変更（event: \{kind.event_name()}）を読めなかった（\{m}）。\{dropped}xcel-serve と画面を同じ版でビルドし直す",
    )
  })
  reload_all(app)
}

///|
/// 何が変わったか分からないときに、全部を取り直す（つなぎ直したときと、event の data を読めなかったとき）。
/// サーバーを起動し直していれば、行の数や結合も変わりうるので、塊だけでなく形から取り直す。
fn reload_all(app : App) -> Unit {
  match app.sheet {
    Some(sv) => reload_layout(app, sv.name, after=refit_selection)
    None => refetch_chunks(app)
  }
  reload_version(app)
  load_comments(app)
  // シートが足されたか、名前が変わったか、消されたかもしれない
  reload_tabs(app)
}
