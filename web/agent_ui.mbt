///|
/// エージェントの変更の一覧のパネル。帯の「エージェントの変更」のボタンか ⌘⌥A（Ctrl+Alt+A）で開け閉めし、
/// 帯の知らせ（flash_ui.mbt）からも開く。ボタンの件数は、版を上げる event と GET /api/book の agent_writes で受け、
/// 一覧（GET /api/agent-changes。人の変更の記録の写しで、書き手の向きが逆）は開いている間だけ読む。
/// 一覧は 1 回の書き込み（changes と removed の version）ごとに 1 行にまとめ、新しい書き込みから並べる。行を押すと
/// 変えた所へ移り、開くとセルごとの「前 → 後」が見える。「一覧を空にする」で POST /api/agent-changes/clear を送って記録を消す。
/// 置き場はコメントのパネルと同じで、片方を開くともう片方を閉じる。

///|
/// 行を開いたときに出すセルの数の上限。超えた分は件数だけを出す（数千のセルを書いた書き込みで DOM を膨らませない）。
let agent_cells_shown = 200

///|
/// 書き込みで変わった 1 セル。
priv struct AgentCell {
  sheet : String
  at : @core.CellRef
  /// 「1 → 2」
  what : String
  /// 書き込みの前（式は種類つき。changes の before と before_kind）と後の中身（after）。一覧から元に戻す本文を作る
  before : @view.RecordedEntry
  after : @view.Entry
  /// このセルを変えた操作（changes の op と styled）。無ければ（op を返す前のサーバー）None で、元に戻せないとみなす
  op : @view.WriteOp?
}

///|
/// 一覧の 1 行。1 回の書き込みの変更。シートをまたぐ書き込み（シートをまたぐ移動、別のシートの式が #REF! になる
/// 削除）も 1 行で、帯の件数（サーバーの agent_writes。版の数）と行の数が揃う。
priv struct AgentWrite {
  /// 書き込みが上げた後の版。同じ版の変更は 1 回の書き込み
  version : Int32
  /// 行に出すシート。消した帯があればそのシート、無ければシートの並びで最初に変わったシート
  sheet : String
  /// 消した帯の（綴り「3〜5行目」, 移る先）。消していなければ None
  removed : (String, @core.Range?)?
  /// 変わったセル。行、列の順
  cells : Array[AgentCell]
}

///|
/// 行の場所（「S!A250」「S!A1:C1000」「S!3〜5行目」）。消した帯があれば帯、無ければ行のシートで変えたセルを囲む範囲。
/// ほかのシートのセルも変えていれば「ほか N シート」を足す（どれかは開くと見える）。
fn AgentWrite::place(self : AgentWrite) -> String {
  let at = match self.removed {
    Some((text, _)) => text
    None =>
      match self.bounds() {
        Some(r) => r.to_a1()
        None => ""
      }
  }
  let others : Array[String] = []
  for c in self.cells {
    if c.sheet != self.sheet && !others.contains(c.sheet) {
      others.push(c.sheet)
    }
  }
  let more = if others.is_empty() {
    ""
  } else {
    " ほか \{others.length()} シート"
  }
  self.sheet + "!" + at + more
}

///|
/// 開いた行のセルの場所。行のシートなら番地だけ、ほかのシートならシートの名前を付ける。
fn AgentWrite::cell_place(self : AgentWrite, c : AgentCell) -> String {
  if c.sheet == self.sheet {
    c.at.to_a1()
  } else {
    c.sheet + "!" + c.at.to_a1()
  }
}

///|
/// 何をしたか（「1 → 2」「3,000 セル」「削除した」）。
fn AgentWrite::what(self : AgentWrite) -> String {
  match (self.removed, self.cells) {
    (Some(_), _) => "削除した"
    (None, [c]) => c.what
    _ => "\{group_digits(self.cells.length())} セル"
  }
}

///|
/// 行のシートで変えたセルを囲む範囲。そのシートのセルが無ければ None。
fn AgentWrite::bounds(self : AgentWrite) -> @core.Range? {
  let mine = self.cells.filter(c => c.sheet == self.sheet)
  guard mine.get(0) is Some(first) else { return None }
  let mut r0 = first.at.row
  let mut c0 = first.at.col
  let mut r1 = first.at.row
  let mut c1 = first.at.col
  for c in mine {
    r0 = @cmp.minimum(r0, c.at.row)
    c0 = @cmp.minimum(c0, c.at.col)
    r1 = @cmp.maximum(r1, c.at.row)
    c1 = @cmp.maximum(c1, c.at.col)
  }
  Some({ start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, })
}

///|
/// 押したときに移る先。消した帯は境のセル、セルは囲む範囲。
fn AgentWrite::at(self : AgentWrite) -> @core.Range? {
  match self.removed {
    Some((_, at)) => at
    None => self.bounds()
  }
}

///|
/// 開いてセルごとに見られるか。1 セルだけの書き込みは、行に「前 → 後」が出ているので開かない。
fn AgentWrite::expandable(self : AgentWrite) -> Bool {
  match self.removed {
    Some(_) => !self.cells.is_empty()
    None => self.cells.length() > 1
  }
}

///|
/// 一覧から元に戻す POST /api/set の本文。変えたセルを before へ書き、expect を after にする（その後にほかで変わった
/// セルはサーバーが書かずに skipped で返す）。人の書き込みとして送るので、戻したセルはエージェントの一覧から外れ、
/// 人の記録（xcel changes）に入る（エージェントが、人が戻したことを読める）。
/// 式は書く前の種類（普通の式か、こぼれる式か）で書き戻す。
/// 削除を含む書き込み、シートをまたぐ書き込み、前が配列数式のセルを含む書き込みは、1 本の set で戻せないので None
/// （半端に戻すボタンを出さない）。値だけを書いた set（WriteOp::revertible）でないセルを含む書き込み（範囲の移動、並べ替え、
/// 表示の形式の付いた set、行の編集、列の名前の変更）も、set で書き戻すと元に戻らないので None。
fn AgentWrite::revert_body(self : AgentWrite) -> @view.SetBody? {
  guard self.removed is None &&
    !self.cells.is_empty() &&
    self.cells.iter().all(c => c.sheet == self.sheet) &&
    self.cells.iter().all(c => c.op.map(o => o.revertible()) == Some(true)) else {
    return None
  }
  let cells = []
  for c in self.cells {
    match @view.undo_change(c.at, c.before, c.after) {
      Ok(w) => cells.push(w)
      Err(_) => return None
    }
  }
  Some({ sheet: self.sheet, cells, base: None, undoes: None, })
}

///|
/// 開いた行の鍵（版）。読み直しで並びが変わっても、同じ書き込みを開いたままにする。
fn AgentWrite::key(self : AgentWrite) -> String {
  self.version.to_string()
}

///|
priv enum AgentLoad {
  Loading
  Ready(Array[AgentWrite])
  Failed(String)
}

///|
priv struct AgentPanel {
  mut load : AgentLoad
  /// 帯のボタンに出す、見ていない書き込みの数（サーバーの agent_writes）
  mut writes : Int32
  /// 開いている行の鍵（AgentWrite::key）
  opened : Array[String]
  /// 読み直しを送って、返事を待っている
  mut fetching : Bool
  /// 待っている間に変更が届いた。返事の後にもう一度読む（続けて届いた変更で、読み直しを重ねて送らない）
  mut stale : Bool
}

///|
fn AgentPanel::new() -> AgentPanel {
  { load: Loading, writes: 0, opened: [], fetching: false, stale: false, }
}

///|
/// changes の before と after（`{"value": …}` か `{"formula": …}`）の見せ方。空は「空」。
fn entry_text(j : Json) -> String {
  match (field(j, "formula"), field(j, "value")) {
    (Some(String(f)), _) => "=" + f
    (_, Some(Null)) | (_, None) => "空"
    (_, Some(String(s))) => s
    (_, Some(True)) => "TRUE"
    (_, Some(False)) => "FALSE"
    (_, Some(Number(n, ..))) => n.to_string()
    (_, Some(v)) => v.stringify()
  }
}

///|
/// セルの中身 e の見せ方（entry_text の型で読んだ版）。空は「空」、エラー値は #N/A などの綴り。
fn entry_shown(e : @view.Entry) -> String {
  match e {
    Formula(f) => "=" + f
    Value(Empty) => "空"
    Value(Text(s)) => s
    Value(Bool(b)) => if b { "TRUE" } else { "FALSE" }
    Value(Number(n)) => n.to_string()
    Value(Error(e)) => e.to_excel()
  }
}

///|
/// changes の 1 件 c の、before か after（j）の見せ方。サーバーがセルの表示の形式で作った文字（key の欄）を使い、
/// 空の文字なら「空」。
fn shown_text(c : Json, key : String, j : Json) -> String {
  match str(field(c, key)) {
    Some(t) if t != "" => t
    _ => entry_text(j)
  }
}

///|
/// GET /api/agent-changes の返事から、一覧の行。changes と removed を version でまとめ、新しい版から並べる。
/// 同じ版の中は、出てきた順（changes はシートの並び、行、列の順）。version の無い件があれば None（画面と違う版の
/// サーバー。別々の書き込みを 1 行にまとめて見せない）。
fn agent_rows_of(j : Json) -> Array[AgentWrite]? {
  let list = (key : String) => {
    match field(j, key) {
      Some(Array(a)) => a
      _ => []
    }
  }
  let version = (x : Json) => {
    match field(x, "version") {
      Some(Number(n, ..)) => Some(n.to_int())
      _ => None
    }
  }
  let out : Array[AgentWrite] = []
  let index : Map[String, Int32] = Map([])
  let group = (v : Int32, sheet : String) => {
    let key = v.to_string()
    match index.get(key) {
      Some(i) => i
      None => {
        index[key] = out.length()
        out.push({ version: v, sheet, removed: None, cells: [], })
        out.length() - 1
      }
    }
  }
  for c in list("changes") {
    guard str(field(c, "sheet")) is Some(sheet) &&
      str(field(c, "at")).bind(a => @core.CellRef::parse(a)) is Some(at) else {
      continue
    }
    guard version(c) is Some(v) &&
      field(c, "before") is Some(bj) &&
      field(c, "after") is Some(aj) &&
      @view.RecordedEntry::of_json(Some(bj), field(c, "before_kind"))
      is Ok(before) &&
      @view.entry_of_json(aj) is Ok(after) else {
      return None
    }
    out[group(v, sheet)].cells.push({
      sheet,
      at,
      what: shown_text(c, "before_text", bj) +
      " → " +
      shown_text(c, "after_text", aj),
      before,
      after,
      op: @view.WriteOp::of_json(field(c, "op"), field(c, "styled")),
    })
  }
  for r in list("removed") {
    guard str(field(r, "sheet")) is Some(sheet) &&
      str(field(r, "range")) is Some(range) else {
      continue
    }
    guard version(r) is Some(v) else { return None }
    // 消した所は詰まって無いので、消した所の境（詰めた後の最初の行か列）へ移る
    let i = group(v, sheet)
    out[i] = {
      ..out[i],
      sheet,
      removed: Some((removed_text(range), removed_at(range))),
    }
  }
  // 版の新しい順。同じ版は出てきた順を保つ（sort_by は安定でないので、出てきた順を後の鍵にする）
  let order = out.mapi((i, w) => (i, w))
  order.sort_by((a, b) => {
    let c = b.1.version.compare(a.1.version)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  Some(order.map(p => p.1))
}

///|
/// removed の range（「3:5」「B:C」「B2:C4」）の見せ方。行か列の丸ごとは帯の知らせと同じ「3〜5行目」「B〜C列」。
fn removed_text(range : String) -> String {
  let parts = range.split(":").map(p => p.to_owned()).collect()
  guard parts is [a, b] else { return range }
  let digits = (s : String) => {
    s != "" && s.iter().all(ch => ch >= '0' && ch <= '9')
  }
  let letters = (s : String) => {
    s != "" && s.iter().all(ch => ch >= 'A' && ch <= 'Z')
  }
  if digits(a) && digits(b) {
    match (@core.CellRef::parse("A" + a), @core.CellRef::parse("A" + b)) {
      (Some(x), Some(y)) => lines_text(Rows, x.row, y.row)
      _ => range
    }
  } else if letters(a) && letters(b) {
    match (@core.CellRef::parse(a + "1"), @core.CellRef::parse(b + "1")) {
      (Some(x), Some(y)) => lines_text(Cols, x.col, y.col)
      _ => range
    }
  } else {
    range
  }
}

///|
/// removed の range（「3:5」「B:C」「B2:C4」）の左上のセルの範囲。
fn removed_at(range : String) -> @core.Range? {
  let first = match range.split(":").next() {
    Some(f) => f.to_owned()
    None => return None
  }
  let cell = match first {
    s if s.iter().all(ch => ch >= '0' && ch <= '9') => "A" + s
    s if s.iter().all(ch => ch >= 'A' && ch <= 'Z') => s + "1"
    s => s
  }
  @core.CellRef::parse(cell).map(a => @core.Range::{ start: a, end: a, })
}

///|
/// パネルと帯のボタンを描く JSON。
/// `{"open", "count", "state": "loading" | "ok" | "failed", "error",
///   "rows": [{"place", "what", "expandable", "expanded", "cells": [{"place", "what"}], "more"}]}`。
/// cells は開いた行だけに、先頭の agent_cells_shown 件まで入れ、残りの件数を more に書く。
fn AgentPanel::model(self : AgentPanel, open~ : Bool) -> Json {
  let (state, error, rows) = match self.load {
    Loading => ("loading", "", [])
    Failed(m) => ("failed", m, [])
    Ready(rows) => ("ok", "", rows)
  }
  {
    "open": Json::boolean(open),
    "count": Json::number(self.writes.to_double()),
    "state": Json::string(state),
    "error": Json::string(error),
    "rows": Json::array(
      rows.map(w => {
        let expanded = w.expandable() && self.opened.contains(w.key())
        let shown = if expanded {
          w.cells.iter().take(agent_cells_shown).collect()
        } else {
          []
        }
        let j : Json = {
          "place": Json::string(w.place()),
          "what": Json::string(w.what()),
          "expandable": Json::boolean(w.expandable()),
          "revertible": Json::boolean(w.revert_body() is Some(_)),
          "expanded": Json::boolean(expanded),
          "cells": Json::array(
            shown.map(c => {
              let cj : Json = {
                "place": Json::string(w.cell_place(c)),
                "what": Json::string(c.what),
              }
              cj
            }),
          ),
          "more": Json::number(
            if expanded {
              (w.cells.length() - shown.length()).to_double()
            } else {
              0.0
            },
          ),
        }
        j
      }),
    ),
  }
}

///|
fn render_agent(app : App, focus~ : Bool = false) -> Unit {
  render_agent_panel(app.agent.model(open=app.side is Agent).stringify(), focus)
  // パネルの開け閉めで格子の幅が変わる
  schedule(app)
}

///|
/// 一覧を読み直す。読んでいる間に頼まれたら、返事の後にもう一度だけ読む。
fn load_agent_changes(app : App) -> Unit {
  let p = app.agent
  if p.fetching {
    p.stale = true
    return
  }
  p.fetching = true
  fetch_text(@view.Route::AgentChanges, [], app.token, fn(status, body) {
    p.fetching = false
    if status != 200 {
      p.load = Failed(
        "エージェントの変更を読めなかった。xcel-serve が動いているかを確かめ、パネルを開き直す",
      )
    } else {
      let j = @json.parse(body) catch { _ => Json::null() }
      match agent_rows_of(j) {
        Some(rows) => {
          p.load = Ready(rows)
          // 記録から消えた書き込みの開いた印を捨てる（一覧を空にする前でも、人の上書きで消えた書き込みがある）
          p.opened.retain(k => rows.iter().any(w => w.key() == k))
        }
        None =>
          p.load = Failed(
            "エージェントの変更の形を読めなかった。xcel-serve と画面を同じ版でビルドし直す",
          )
      }
    }
    render_agent(app)
    if p.stale {
      p.stale = false
      load_agent_changes(app)
    }
  })
}

///|
/// パネルを開く（帯のボタン、⌘⌥A、帯の知らせの「一覧を開く」）。コメントのパネルは閉じる（同じ置き場）。
/// 読めている一覧は読み直す間も出しておく（読み直すたびに「読んでいる…」へ戻して行の focus を失わない）。
fn open_agent_changes(app : App) -> Unit {
  set_side(app, Agent)
  if app.agent.load is Failed(_) {
    app.agent.load = Loading
  }
  render_agent(app, focus=true)
  load_agent_changes(app)
}

///|
/// 版を上げる event、GET /api/book、一覧を空にした event の agent_writes（見ていない書き込みの数。無ければ None）を
/// 受けた後の（ボタンの件数, 一覧を読み直すか）。一覧は開いている間だけ、どの event でも読み直す（人が
/// 複数セルの書き込みの 1 セルだけを上書きすると、件数は同じでも一覧が変わる）。閉じていれば読まない（数千の
/// セルの一覧を送らせない）。
fn agent_event(current : Int32, writes : Int32?, open~ : Bool) -> (Int32, Bool) {
  (writes.unwrap_or(current), open)
}

///|
fn agent_writes_event(app : App, writes : Int32?) -> Unit {
  let p = app.agent
  let (now, reload) = agent_event(p.writes, writes, open=app.side is Agent)
  let changed = now != p.writes
  p.writes = now
  if reload {
    load_agent_changes(app)
  } else if changed {
    render_agent_button(app)
  }
}

///|
/// 帯のボタンだけを描き直す（閉じているパネルの件数が変わった）。格子の幅は変わらないので描き直さない。
fn render_agent_button(app : App) -> Unit {
  render_agent_panel(app.agent.model(open=app.side is Agent).stringify(), false)
}

///|
/// パネルの操作。kind は toggle（帯のボタンと ⌘⌥A）、row（i は行の番号）、expand（i の行を開くか閉じる）、
/// cell（i の行の j 番目のセル）、seen、close。
fn agent_action(app : App, kind : String, i : Int32, j : Int32) -> Unit {
  let p = app.agent
  match kind {
    "toggle" =>
      if app.side is Agent {
        set_side(app, Closed)
        focus_editor()
      } else {
        open_agent_changes(app)
      }
    "row" | "cell" =>
      if p.load is Ready(rows) && rows.get(i) is Some(w) {
        let (sheet, at) = if kind == "cell" {
          match w.cells.get(j) {
            Some(c) => (c.sheet, Some(@core.Range::{ start: c.at, end: c.at, }))
            None => return
          }
        } else {
          (w.sheet, w.at())
        }
        // 狭い幅ではパネルが下から出るシートで格子を覆い、移った先が隠れるので閉じる
        if narrow_screen() {
          set_side(app, Closed)
        }
        focus_editor()
        go_to_flash(app, sheet, at)
      }
    "expand" =>
      if p.load is Ready(rows) && rows.get(i) is Some(w) {
        let key = w.key()
        match p.opened.search(key) {
          Some(k) => p.opened.remove(k) |> ignore
          None => p.opened.push(key)
        }
        render_agent_panel(p.model(open=app.side is Agent).stringify(), false)
      }
    "seen" =>
      app.post(@view.Route::AgentChangesClear, "{}", fn(status, _) {
        if status == 200 {
          p.load = Ready([])
          p.writes = 0
          p.opened.clear()
          agent_changes_cleared(app)
          announce("エージェントの変更の一覧を空にした", false)
        } else {
          // 一覧は読めているので消さず、断りだけを帯の下に出す
          app.notify(n => {
            n.refused(
              "エージェントの変更の一覧を空にできなかった。xcel-serve が動いているかを確かめ、もう一度「一覧を空にする」を押す",
            )
          })
        }
        // 「一覧を空にする」のボタンは空の一覧では隠れるので、focus をパネルの見出しに移す（body に落とさない）
        render_agent(app, focus=true)
      })
    "revert" =>
      if p.load is Ready(rows) &&
        rows.get(i).bind(w => w.revert_body()) is Some(body) {
        // 人の書き込みなので、⌘Z で Claude の中身へ戻せる歩を積む。一覧は event で読み直す
        send_set(app, body.to_json(), fn(step) { app.history.wrote(step) }, fn() {
          ()
        })
      }
    "close" => {
      set_side(app, Closed)
      focus_editor()
    }
    _ => ()
  }
}

///|
/// ⌘Z で戻す歩が無いときの吹き出し。Claude の変更（見ていない書き込み agent_writes）があれば、人の ⌘Z では
/// 戻らず一覧から戻せることを言う。やり直す（undo が偽）のときと、並びが古くて歩を捨てた（dropped。その断りが出る）
/// ときは出さない。
fn no_undo_hint(undo : Bool, dropped : Int32, agent_writes : Int32) -> String? {
  if undo && dropped == 0 && agent_writes > 0 {
    Some(
      "元に戻す操作は無い。Claude の変更は ⌘Z では戻らないので、帯の「エージェントの変更」の一覧の「元に戻す」で戻す",
    )
  } else {
    None
  }
}
