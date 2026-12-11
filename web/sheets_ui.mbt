///|
/// シートのタブの「+」で足し、ダブルクリック（F2、右クリックのメニュー）で名前を変え、メニューの「削除」で消す。
/// 送るのは POST /api/sheets/add、/api/sheets/rename、/api/sheets/delete。通った後のタブは、届いた event: sheets で
/// /api/book を取り直して作る（on_sheets）。削除は元に戻せないので、確認の dialog を出してから送る。

///|
/// 足すシートの既定の名前。Excel と同じく「Sheet」に番号を付け、シートの数の次の番号から、使われていない番号を探す
/// （大文字小文字を区別しない。非表示のシートの名前も避ける）。
fn next_sheet_name(all : Array[String]) -> String {
  let used = all.map(s => @core.name_key(s))
  let mut n = all.length() + 1
  while used.contains("sheet\{n}") {
    n += 1
  }
  "Sheet\{n}"
}

///|
/// シートの編集の後に開くシート。今のシート cur が残っていれば（名前を変えたなら新しい名前で）それ、消えていれば
/// 前に並んでいた位置 at（タブの番号）に今いるシート。タブが無ければ None。
fn sheet_after_edit(
  edit : @core.SheetEdit,
  cur : String,
  at : Int32,
  names : Array[String],
) -> String? {
  // 今のシートが消されたら、名前は元のまま（タブに無いので、下で位置から選ぶ）
  let now = match @core.sheet_after(cur, edit) {
    Named(name) => name
    Gone => cur
  }
  if names.contains(now) {
    return Some(now)
  }
  names.get(@cmp.minimum(at, names.length() - 1))
}

///|
/// 帯の「+」。既定の名前で末尾に足し、通ったら開く。
/// 名前の変更と削除は、届いた event: sheets だけでタブを取り直す（履歴とシートの付け替えを on_sheets の 1 か所で行うため）。
/// 足すときだけ返事でもタブを取り直すのは、足したシートを開くため。つながりが切れている間の変更は、つなぎ直したときに取り直す。
fn add_sheet(app : App) -> Unit {
  let name = next_sheet_name(app.tabs.all_sheets)
  send_sheet(app, @view.SheetBody::Add(name~, base=Some(app.version)), fn() {
    // event: sheets で取り直したタブにこの名前が入ったら開く（返事と event のどちらが先に着いても開く）
    app.tabs.open_after_tabs = Some(name)
    reload_tabs(app)
  })
}

///|
/// タブ i の名前を、タブの上の欄で直し始める。text は欄に入れておく文字（断られた後は打った文字）。
/// Enter で送って断られたら、打った文字のまま欄を開き直す。欄の外へ focus を移して送ったものが断られたら、開き直さない
/// （移った先から focus を奪い返すと、無効な名前のままでは Esc を押すまで抜けられない）。理由は帯に出る。
fn start_rename(app : App, i : Int32, text : String) -> Unit {
  guard app.tabs.names.get(i) is Some(from) else { return }
  start_tab_rename(i, text, fn(to, by_enter) {
    if to == from {
      show_tabs(app)
      return
    }
    send_sheet(
      app,
      @view.SheetBody::Rename(sheet=from, name=to, base=Some(app.version)),
      fn() { () },
      on_fail=() => {
        show_tabs(app)
        // 待つ間にタブが作り直されていることがあるので、番号でなく名前で引き直す
        if by_enter && app.tabs.names.search(from) is Some(j) {
          start_rename(app, j, to)
        }
      },
    )
  })
}

///|
/// タブ i のシートを消すかを確かめ、消すと答えたら送る。
fn ask_delete(app : App, i : Int32) -> Unit {
  guard app.tabs.names.get(i) is Some(sheet) else { return }
  confirm_sheet_delete(i, sheet, fn() {
    send_sheet(app, @view.SheetBody::Delete(sheet~, base=Some(app.version)), fn() {
      ()
    })
  })
}

///|
/// シートの口へ送る。断られたら帯に理由を出して on_fail を呼ぶ。
fn send_sheet(
  app : App,
  body : @view.SheetBody,
  on_ok : () -> Unit,
  on_fail~ : () -> Unit = () => (),
) -> Unit {
  let (op, what) = match body {
    Add(..) => (@view.AddSheet, "シートを足せなかった")
    Rename(..) =>
      (@view.RenameSheet, "シートの名前を変えられなかった")
    Delete(..) => (@view.DeleteSheet, "シートを消せなかった")
    Move(..) => (@view.MoveSheet, "シートを移せなかった")
  }
  app.post(@view.Route::Sheets(op), body.to_json().stringify(), fn(
    status,
    text,
  ) {
    let reply = @json.parse(text) catch { _ => Json::null() }
    if status != 200 {
      app.notify(n => {
        n.refused(
          "\{what}（\{status}）: " +
          @view.error_of_reply(reply).unwrap_or(text),
        )
      })
      on_fail()
      return
    }
    note_version(app, reply)
    on_ok()
  })
}

///|
/// タブを今のシートの並びで作り直し、開いている（開こうとしている）シート app.tabs.tab のタブを選ぶ。並びに無ければどれも選ばない。
fn show_tabs(app : App) -> Unit {
  let active = app.tabs.names.search(app.tabs.tab).unwrap_or(-1)
  render_tabs(
    FixedArray::from_array(app.tabs.names),
    active,
    fn(j) {
      app.select_after_open = None
      open_sheet(app, j)
    },
    fn(kind, j) {
      match kind {
        "rename" => start_rename(app, j, app.tabs.names.get(j).unwrap_or(""))
        "delete" => ask_delete(app, j)
        // メニューの左右は、隣のタブの前か後ろの隙間へ落としたのと同じ
        "left" => move_sheet(app, j, j - 1)
        "right" => move_sheet(app, j, j + 2)
        // 帯の元に戻すとやり直すのボタンと同じ（打っている途中は断る）
        "undo" | "redo" => format_action(app, kind, "")
        _ => ()
      }
    },
    fn(j, slot) { move_sheet(app, j, slot) },
  )
}

///|
/// タブ（見えるシート）の moving 番目を、タブの間の slot 番目（0 は最初のタブの前、visible の長さは最後のタブの後。
/// 動かすタブ自身の両隣も数える）へ落としたときの、移した後の全部の並びの位置（POST /api/sheets/move の to）。
/// 隠したシートはタブに出ないので、落とした所の前の見えるタブのすぐ後に置く。前に見えるタブが無ければ（先頭に落とした）、
/// 次の見えるタブのすぐ前に置く。隠したシートは、ほかのシートとの前後を保つ。タブの並びが変わらない（自分の両隣の隙間）か、
/// 動かないなら None。
/// all は全部のシートの名前の並び、visible はタブの並び（all の順の部分列）。
fn sheet_drop_index(
  all : Array[String],
  visible : Array[String],
  moving : Int32,
  slot : Int32,
) -> Int32? {
  guard visible.get(moving) is Some(name) && all.search(name) is Some(from) else {
    return None
  }
  // 自分の両隣の隙間はタブの並びが変わらない。隠したシートとの前後だけを変える送りはしない
  if slot == moving || slot == moving + 1 {
    return None
  }
  let rest = all.filter(n => n != name)
  // 落とした所の前の、動かすタブでない見えるタブ
  let mut prev = None
  for k = @cmp.minimum(slot, visible.length()) - 1; k >= 0; k = k - 1 {
    if k != moving {
      prev = Some(visible[k])
      break
    }
  }
  let to = match prev {
    Some(p) => rest.search(p).map(i => i + 1)
    None => visible.iter().find_first(n => n != name).bind(n => rest.search(n))
  }
  match to {
    Some(t) if t != from => Some(t)
    _ => None
  }
}

///|
/// タブ i を、タブの間の slot 番目（sheet_drop_index）へ移す。タブのドラッグと、メニューの「左へ移す」「右へ移す」。
/// 通ったら元に戻すの 1 歩を積む。タブは届いた event: sheets で取り直す（on_sheets）。
fn move_sheet(app : App, i : Int32, slot : Int32) -> Unit {
  guard app.tabs.names.get(i) is Some(sheet) &&
    sheet_drop_index(app.tabs.all_sheets, app.tabs.names, i, slot) is Some(to) else {
    return
  }
  send_step(
    app,
    SheetMoveApi,
    @view.SheetBody::Move(sheet~, to~, base=Some(app.version)).to_json(),
    fn(step) { app.history.wrote(step) },
    fn() { () },
  )
}

///|
/// /api/book のシートの一覧 sheets で、タブの並び（見えるシート）と全部のシートの名前を入れ直す。
fn take_sheet_list(app : App, sheets : Array[@view.BookSheet]) -> Unit {
  app.tabs.names.clear()
  app.tabs.all_sheets.clear()
  for s in sheets {
    app.tabs.all_sheets.push(s.name)
    if !s.hidden {
      app.tabs.names.push(s.name)
    }
  }
}

///|
/// シートの並びを取り直してタブを作り直す。after は並びを入れた後に呼ぶ。足したシートを開くのを待っていれば開く。
fn reload_tabs(app : App, after~ : (App) -> Unit = _ => ()) -> Unit {
  fetch_text(@view.Route::Book, [], app.token, fn(status, body) {
    guard status == 200 else { return }
    let r = match read_book(body) {
      Ok(r) => r
      Err(m) => {
        app.notify(n => n.refused(m))
        return
      }
    }
    take_sheet_list(app, r.sheets)
    after(app)
    match app.tabs.open_after_tabs {
      Some(name) if app.tabs.names.search(name) is Some(i) => {
        app.tabs.open_after_tabs = None
        open_sheet(app, i)
      }
      _ => show_tabs(app)
    }
  })
}

///|
/// シートが足されたか、名前が変わったか、消されたか、並べ替えられた（event: sheets。自分の変更も、ほかの画面や CLI の変更も
/// 届く）。元に戻すの列のシートの名前と式を直し（並べ替えでは行と列の歩を残す）、タブを取り直し、今のシートが消えたら隣のシートを開く。
/// コメントの範囲のシートの名前もサーバーが直すので、読み直す。
fn on_sheets(app : App, r : @view.SheetReply) -> Unit {
  let e = r.edit
  if dropped_sheet_steps_text(
      // 編集の前の全部の並び（隠したシートも数える。3D 参照の端と、並べ替えの歩の位置はこの並びの番号）
      app.history.apply_sheet_edit(e, sheets=app.tabs.all_sheets),
    )
    is Some(text) {
    app.notify(n => n.refused(text))
  }
  load_comments(app)
  // 計算し直して値の変わったセルがある（削除で #REF! になった式、並べ替えで並びの変わる 3D 参照と SHEET、その下流）。
  // どのシートのセルかは返事に無いので、CellValues の event と同じく今のシートの見える塊を取り直す
  if r.changed > 0 {
    if !app.is_editing() {
      load_input(app)
    }
    refetch_chunks(app)
  }
  // 今のシートは、開く途中でも新しいシートを指す app.tabs.tab で決める
  let c = app.tabs.tab
  let at = app.tabs.names.search(c).unwrap_or(0)
  if e is Rename(from~, to~) && from == c {
    app.tabs.tab = to
  }
  reload_tabs(app, after=app => {
    guard c != "" else { return }
    match e {
      // 今のシートの名前が変わっただけなら、選んだセルとスクロールを残して形を取り直す
      Rename(from~, to~) if from == c => {
        set_hash_param("s", to)
        show_tabs(app)
        reload_layout(app, to)
      }
      // 今のシートが消えたら、同じ位置のシートを開く（足したシートを開くのを待っていれば、そちらを先にする）
      _ if !app.tabs.names.contains(c) && app.tabs.open_after_tabs is None =>
        app.tabs.open_after_tabs = sheet_after_edit(e, c, at, app.tabs.names)
      _ => ()
    }
  })
}

///|
/// シートの名前の変更か削除で、元に戻すの歩を捨てたときに帯に出す文。捨てていなければ None。
fn dropped_sheet_steps_text(dropped : Int32) -> String? {
  if dropped <= 0 {
    None
  } else {
    Some(
      "シートが消されたので、そのシートに書いた \{dropped} 件の操作を元に戻せなくなった",
    )
  }
}
