///|
/// エージェントの変更の一覧のパネル。帯の知らせ（flash_ui.mbt）を押すと開き、サーバーの GET /api/agent-changes
/// （人の変更の記録の写しで、書き手の向きが逆）を「シート!番地 前 → 後」で並べる。行を押すとそのセルへ移り、
/// 「見た」で POST /api/agent-changes/clear を送って記録を消す。置き場はコメントのパネルと同じで、片方を開くと
/// もう片方を閉じる。

///|
/// 一覧の 1 行。
priv struct AgentRow {
  /// 場所（「S!A250」「S!3:5」）
  place : String
  /// 何をしたか（「1 → 2」「削除した」）
  what : String
  sheet : String
  /// 移る先
  at : @core.Range?
}

///|
priv enum AgentLoad {
  Loading
  Ready(Array[AgentRow])
  Failed(String)
}

///|
priv struct AgentPanel {
  mut open : Bool
  mut load : AgentLoad
}

///|
fn AgentPanel::new() -> AgentPanel {
  { open: false, load: Loading, }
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
/// GET /api/agent-changes の返事から、一覧の行。セルの変更の後に、消した行、列、セルの帯を並べる。
fn agent_rows(j : Json) -> Array[AgentRow] {
  let list = (key : String) => {
    match field(j, key) {
      Some(Array(a)) => a
      _ => []
    }
  }
  let out = []
  for c in list("changes") {
    guard str(field(c, "sheet")) is Some(sheet) &&
      str(field(c, "at")) is Some(at) else {
      continue
    }
    let before = entry_text(field(c, "before").unwrap_or(Json::null()))
    let after = entry_text(field(c, "after").unwrap_or(Json::null()))
    out.push({
      place: sheet + "!" + at,
      what: before + " → " + after,
      sheet,
      at: @core.CellRef::parse(at).map(a => @core.Range::{ start: a, end: a, }),
    })
  }
  for r in list("removed") {
    guard str(field(r, "sheet")) is Some(sheet) &&
      str(field(r, "range")) is Some(range) else {
      continue
    }
    // 消した所は詰まって無いので、消した所の境（詰めた後の最初の行か列）へ移る
    out.push({
      place: sheet + "!" + range,
      what: "削除した",
      sheet,
      at: removed_at(range),
    })
  }
  out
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
/// パネルを描く JSON。`{"open", "state": "loading" | "ok" | "failed", "error", "rows": [{"place", "what"}]}`。
fn AgentPanel::model(self : AgentPanel) -> Json {
  let (state, error, rows) = match self.load {
    Loading => ("loading", "", [])
    Failed(m) => ("failed", m, [])
    Ready(rows) => ("ok", "", rows)
  }
  {
    "open": Json::boolean(self.open),
    "state": Json::string(state),
    "error": Json::string(error),
    "rows": Json::array(
      rows.map(r => {
        let j : Json = {
          "place": Json::string(r.place),
          "what": Json::string(r.what),
        }
        j
      }),
    ),
  }
}

///|
fn render_agent(app : App, focus~ : Bool = false) -> Unit {
  render_agent_panel(app.agent.model().stringify(), focus)
  // パネルの開け閉めで格子の幅が変わる
  schedule(app)
}

///|
/// 一覧を読み直す。
fn load_agent_changes(app : App) -> Unit {
  fetch_text("/api/agent-changes", app.token, fn(status, body) {
    let p = app.agent
    if status != 200 {
      p.load = Failed(
        "エージェントの変更を読めなかった。xcel-serve が動いているかを確かめ、パネルを開き直す",
      )
    } else {
      let j = @json.parse(body) catch { _ => Json::null() }
      p.load = Ready(agent_rows(j))
    }
    render_agent(app)
  })
}

///|
/// パネルを開く（帯の知らせの「一覧を開く」）。コメントのパネルは閉じる（同じ置き場）。
/// FIXME: 「両方は開かない」を comments.open と agent.open の 2 つの Bool で守っている。App に Side { Closed | Comments | Agent } を
/// 1 つ持たせて型で止める。今は、シートを開く前（comment_around が None）だとコメントのパネルが描き直されずに残る
fn open_agent_changes(app : App) -> Unit {
  if app.comments.open {
    app.comments.open = false
    render_comments(app, "")
  }
  app.agent.open = true
  app.agent.load = Loading
  render_agent(app, focus=true)
  load_agent_changes(app)
}

///|
/// CLI の変更の event を受けた。パネルを開いていれば読み直す。
fn agent_changes_event(app : App) -> Unit {
  if app.agent.open {
    load_agent_changes(app)
  }
}

///|
/// パネルの操作。kind は row（arg は行の番号）、seen、close。
fn agent_action(app : App, kind : String, arg : Int32) -> Unit {
  let p = app.agent
  match kind {
    "row" =>
      if p.load is Ready(rows) && rows.get(arg) is Some(r) {
        // 狭い幅ではパネルが下から出るシートで格子を覆い、移った先が隠れるので閉じる
        if narrow_screen() {
          p.open = false
          render_agent(app)
        }
        focus_editor()
        go_to_flash(app, r.sheet, r.at)
      }
    "seen" =>
      post_json("/api/agent-changes/clear", app.token, app.client, "{}", fn(
        status,
        _,
      ) {
        if status == 200 {
          p.load = Ready([])
          announce("エージェントの変更を見たことにした", false)
        } else {
          // 一覧は読めているので消さず、断りだけを帯の下に出す
          app.edit_error = "エージェントの変更を見たことにできなかった（\{status}）。xcel-serve が動いているかを確かめ、もう一度「見た」を押す"
          show_errors(app)
        }
        // 「見た」のボタンは空の一覧では隠れるので、focus をパネルの見出しに移す（body に落とさない）
        render_agent(app, focus=true)
      })
    "close" => {
      p.open = false
      render_agent(app)
      focus_editor()
    }
    _ => ()
  }
}
