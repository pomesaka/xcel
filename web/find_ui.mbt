///|
/// 検索と置換（⌘F、⌘H か Ctrl+H）。開いているシートの合うセルを GET /api/find で取り、次と前へ選んで見せる。
/// 置換は数式バーの文字を書き換えて POST /api/set で送る。全部の置換は 1 回の /api/set で、元に戻すの 1 歩になる。
/// 取った一覧は、シート、版、条件が同じ間だけ使い回す（版が変われば取り直す）。

///|
priv struct FindState {
  mut open : Bool
  /// 置換の行を出しているか。出している間は Formulas で探す
  mut replace : Bool
  mut look_in : @view.FindIn
  mut match_case : Bool
  mut whole_cell : Bool
  mut hits : Array[FoundCell]
  mut truncated : Bool
  /// hits を取ったときのシート、版、条件。同じなら取り直さない。取っていなければ None
  mut key : FindKey?
  /// 遅れて届いた古い返事を捨てる番号
  mut seq : Int32
  mut busy : Bool
  /// 取り直している条件。同じ条件の取り直しを 2 回送らない
  mut fetching : FindKey?
  /// 取り直しを待っている処理。取り直している間に条件か版が変わって取り直し直しても捨てず、
  /// 最後の返事で全部を呼ぶ（置換の後の「次へ」が、自分の書き込みの change で取り直した返事に負けないように）
  waiters : Array[(SheetView) -> Unit]
}

///|
fn FindState::new() -> FindState {
  {
    open: false,
    replace: false,
    look_in: Values,
    match_case: false,
    whole_cell: false,
    hits: [],
    truncated: false,
    key: None,
    seq: 0,
    busy: false,
    fetching: None,
    waiters: [],
  }
}

///|
/// 今の条件。探す文字が空なら None。
fn find_query(app : App) -> @view.FindQuery? {
  let text = find_text()
  guard text != "" else { return None }
  let f = app.find
  Some({
    text,
    look_in: if f.replace {
      Formulas
    } else {
      f.look_in
    },
    match_case: f.match_case,
    whole_cell: f.whole_cell,
  })
}

///|
/// 取った hits の鍵。sheet で、送る URL が url の検索を、版 version で取った。シートは URL にも入るが、
/// 今のシートの hits かを見る find_count が URL を読まずに済むよう、別の欄で持つ。
#derive(Eq)
priv struct FindKey {
  sheet : String
  version : Int32
  url : String
}

///|
/// 検索の欄の横に出す数。hits が sheet で版 version に取ったものでなければ空（版が上がって取り直すまでの間に、
/// 古い数を出さない）。
fn find_count(
  f : FindState,
  sheet : String,
  version : Int32,
  cursor : @core.CellRef,
) -> String {
  guard f.key is Some(k) && k.sheet == sheet && k.version == version else {
    return ""
  }
  find_count_text(f.hits.length(), f.truncated, replace_target(f.hits, cursor))
}

///|
/// 面を描き直す。数の文は、選んでいるセルが何番目の合うセルかも出す。
fn show_find(app : App) -> Unit {
  let f = app.find
  let count = match (app.sheet, find_query(app)) {
    (Some(sv), Some(_)) => find_count(f, sv.name, app.version, app.sel.cursor)
    _ => ""
  }
  render_find(
    Json::object({
      "open": Json::boolean(f.open),
      "replace": Json::boolean(f.replace),
      "look_in": Json::string(
        match (f.replace, f.look_in) {
          (true, _) | (_, Formulas) => "formulas"
          _ => "values"
        },
      ),
      "match_case": Json::boolean(f.match_case),
      "whole_cell": Json::boolean(f.whole_cell),
      "count": Json::string(count),
      "busy": Json::boolean(f.busy),
    }).stringify(),
  )
}

///|
/// ⌘F（replace が偽）か ⌘H で面を開き、探す文字の欄へ移る。
fn open_find(app : App, replace : Bool) -> Unit {
  app.find.open = true
  app.find.replace = replace
  show_find(app)
  focus_find(replace)
  refresh_find(app)
}

///|
fn close_find(app : App) -> Unit {
  app.find.open = false
  drop_find_fetch(app.find)
  show_find(app)
  focus_editor()
}

///|
/// 合うセルの一覧を、今のシート、版、条件で持っていなければ取り直し、then を呼ぶ。
/// 探す文字が空か、シートを開いていなければ一覧を空にして then を呼ばない。
fn with_hits(app : App, then : (SheetView) -> Unit) -> Unit {
  let f = app.find
  guard app.sheet is Some(sv) && find_query(app) is Some(q) else {
    drop_find_fetch(f)
    f.hits = []
    f.truncated = false
    f.key = None
    show_find(app)
    return
  }
  let query = [("name", sv.name)] + q.to_params()
  // 鍵は版と送る URL。URL は 1 度だけ組んで、そのまま送る
  let url = api_url(@view.Route::Find, Get, query)
  let key = Some({ sheet: sv.name, version: app.version, url, })
  if f.key == key && !f.busy {
    then(sv)
    return
  }
  f.waiters.push(then)
  if f.busy && f.fetching == key {
    return
  }
  f.fetching = key
  f.seq += 1
  let seq = f.seq
  f.busy = true
  show_find(app)
  fetch_url(url, app.token, fn(status, body) {
    guard seq == f.seq else { return }
    f.busy = false
    let waiters = f.waiters.copy()
    f.waiters.clear()
    let j = @json.parse(body) catch { _ => Json::null() }
    guard status == 200 && found_of_reply(j) is Some((hits, truncated)) else {
      f.hits = []
      f.key = None
      app.edit_error = "探せなかった（\{status}）: " +
        str(field(j, "error")).unwrap_or(body)
      show_errors(app)
      show_find(app)
      return
    }
    f.hits = hits
    f.truncated = truncated
    f.key = key
    show_find(app)
    // 取っている間に別のシートを開いていたら、選ばない
    guard app.sheet is Some(now) && now.name == sv.name else { return }
    for w in waiters {
      w(now)
    }
  })
}

///|
/// 数の文だけを今の条件で取り直す（打った文字、条件、ほかからの変更）。
fn refresh_find(app : App) -> Unit {
  if app.find.open {
    with_hits(app, fn(_) { show_find(app) })
  }
}

///|
/// 選んでいるセルから forward の向きへ、次に合うセルを選んで見せる。
/// 隠れた行と列（手で隠した、オートフィルターで隠れた）のセルは飛ばす（Excel と同じ）。
fn find_go(app : App, forward : Bool) -> Unit {
  with_hits(app, fn(sv) {
    let shown = app.find.hits.filter(h => {
      h.row < sv.rows.count() &&
      h.col < sv.cols.count() &&
      sv.rows.size(h.row) > 0.0 &&
      sv.cols.size(h.col) > 0.0
    })
    match find_step(shown, app.sel.cursor, forward) {
      Some(i) => {
        let h = shown[i]
        select_cell(app, h.row, h.col)
        match app.sheet {
          Some(sv) => {
            let (x, y, w, ht) = cell_rect(sv, h.row, h.col)
            dodge_find(x, y, w, ht)
          }
          None => ()
        }
      }
      None =>
        if !app.find.hits.is_empty() {
          app.edit_error = "合う \{group_digits(app.find.hits.length())} 件は、どれも隠れた行か列にある"
          show_errors(app)
        }
    }
    show_find(app)
  })
}

///|
/// 1 つ置換する。選んでいるセルが合うセルなら書き換えて次へ進み、そうでなければ次に合うセルを選ぶだけにする（Excel と同じ）。
fn replace_one(app : App) -> Unit {
  with_hits(app, fn(sv) {
    guard find_query(app) is Some(q) &&
      replace_target(app.find.hits, app.sel.cursor) is Some(i) else {
      find_go(app, true)
      return
    }
    let writes = replace_all_writes(
      [app.find.hits[i]],
      false,
      q,
      find_with_text(),
      sv.merges,
      date_system(app),
      today=app.today,
    )
    guard writes is Ok(cells) && !cells.is_empty() else {
      find_go(app, true)
      return
    }
    let body : @view.SetBody = {
      sheet: sv.name,
      cells,
      base: Some(app.version),
      undoes: None,
    }
    send_set(
      app,
      body.to_json(),
      fn(step) {
        app.history.wrote(step)
        find_go(app, true)
      },
      fn() { () },
    )
  })
}

///|
/// 合うセルを全部置換する。1 回の /api/set で送り、元に戻すの 1 歩にする。
fn replace_all(app : App) -> Unit {
  with_hits(app, fn(sv) {
    guard find_query(app) is Some(q) else { return }
    match
      replace_all_writes(
        app.find.hits,
        app.find.truncated,
        q,
        find_with_text(),
        sv.merges,
        date_system(app),
        today=app.today,
      ) {
      Err(why) => {
        app.edit_error = why
        show_errors(app)
      }
      Ok([]) => {
        app.edit_error = "置換するセルが無い"
        show_errors(app)
      }
      Ok(cells) => {
        let body : @view.SetBody = {
          sheet: sv.name,
          cells,
          base: Some(app.version),
          undoes: None,
        }
        send_set(
          app,
          body.to_json(),
          fn(step) {
            app.history.wrote(step)
            refresh_find(app)
          },
          fn() { () },
          note="\{group_digits(cells.length())} セルを置換した",
        )
      }
    }
  })
}

///|
fn date_system(app : App) -> @core.DateSystem {
  if app.date1904 {
    Date1904
  } else {
    Date1900
  }
}

///|
/// 面の操作（setup_find の on_event）。
fn on_find_event(app : App, kind : String, arg : String) -> Unit {
  let f = app.find
  match kind {
    "query" => refresh_find(app)
    "next" => find_go(app, true)
    "prev" => find_go(app, false)
    "close" => close_find(app)
    "in" => {
      f.look_in = if arg == "formulas" { Formulas } else { Values }
      refresh_find(app)
    }
    "case" => {
      f.match_case = !f.match_case
      refresh_find(app)
    }
    "whole" => {
      f.whole_cell = !f.whole_cell
      refresh_find(app)
    }
    "mode" => {
      f.replace = !f.replace
      show_find(app)
      focus_find(f.replace)
      refresh_find(app)
    }
    "replace" => replace_one(app)
    "replace_all" => replace_all(app)
    "undo" => revert(app, true)
    "redo" => revert(app, false)
    _ => ()
  }
}

///|
/// 取り直しの返事を待たない（閉じた、探す文字を空にした）。遅れて届いた返事は seq で捨てる。
fn drop_find_fetch(f : FindState) -> Unit {
  f.seq += 1
  f.busy = false
  f.waiters.clear()
}
