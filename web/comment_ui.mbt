///|
/// コメントのパネルを画面につなぐ。サーバーとのやりとり、操作、格子の印。
/// 状態と DOM に渡す形は comment_panel.mbt、DOM は dom_comments.mbt にある。

///|
/// パネルの外の、画面の今の状態。シートを開く前は None。
fn comment_around(app : App) -> Around? {
  guard app.sheet is Some(sv) else { return None }
  let m = app.range(sv)
  Some({
    names: app.names,
    sheet: sv.name,
    at: (app.sel_r, app.sel_c),
    range: { start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
    today: today_iso(),
    connected: app.conn_error == "",
  })
}

///|
/// パネルと帯のコメントの入口を描き直す。focus は描いた後に focus を移す先（render_comment_panel の説明）、
/// clear は描いた後に空にする書く欄（"new-text" か "reply-text"、無ければ空）。
fn render_comments(app : App, focus : String, clear~ : String = "") -> Unit {
  guard comment_around(app) is Some(around) else { return }
  render_comment_panel(app.comments.model(around).stringify(), focus, clear)
}

///|
/// コメントの全部を読み直す。最初と、つなぎ直したときと、行を挿入か削除したとき（サーバーが範囲をずらす）。
fn load_comments(app : App) -> Unit {
  fetch_text("/api/comments", app.token, fn(status, body) {
    let p = app.comments
    if status != 200 {
      p.load = Failed(load_reason(status, body))
      render_comments(app, "")
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    let _ = p.book.reset(j)
    p.load = Loaded
    render_comments(app, "")
    schedule(app)
  })
}

///|
/// 読めなかったか送れなかった理由。サーバーの断り（{"error"}）があればそれ、無ければつながりの失敗。
fn load_reason(status : Int32, body : String) -> String {
  if status == 0 {
    return "xcel-serve とつながっていない。ターミナルで xcel-serve <ブック> を起動し直してから、もう一度押す"
  }
  let j = @json.parse(body) catch { _ => Json::null() }
  match j {
    Object({ "error": String(msg), .. }) => msg
    _ =>
      "xcel-serve が \{status} を返した。xcel-serve と画面を同じ版でビルドし直す"
  }
}

///|
/// SSE の event: comment の data から、変わったコメントを読む。読めなければ None（今の中身を残す）。
fn comment_of_event(data : String) -> @comment.Comment? {
  let j = @json.parse(data) catch { _ => return None }
  guard j is Object({ "comment": c, .. }) else { return None }
  Some(@comment.Comment::from_json(c)) catch {
    _ => None
  }
}

///|
/// 変わったコメントを入れ、返事が付いたら読み上げる。
fn take_comment(app : App, c : @comment.Comment) -> Unit {
  let before = app.comments.book.items
    .search_by(x => x.id == c.id)
    .map(i => comment_status(app.comments.book.items[i]))
  app.comments.book.put(c)
  if comment_status(c) is Replied && !(before is Some(Replied)) {
    announce("\{c.range.to_a1()} に Claude の返事が付いた", false)
  }
  render_comments(app, "")
  schedule(app)
}

///|
/// コメントの書き込みを送る。送っている間は sending を立て、ほかの書き込みを受けない。
/// 返事のコメントを入れてから done を呼ぶ。送れなければ send_error に理由を置く。
fn send_comment(
  app : App,
  url : String,
  body : Json,
  sending : Sending,
  done : (@comment.Comment) -> Unit,
) -> Unit {
  let p = app.comments
  guard p.sending is None else { return }
  p.sending = Some(sending)
  p.send_error = None
  render_comments(app, "")
  post_json(url, app.token, body.stringify(), fn(status, text) {
    p.sending = None
    let c = if status == 200 { comment_of_event(text) } else { None }
    match c {
      Some(c) => {
        p.book.put(c)
        done(c)
        schedule(app)
      }
      None => {
        let reason = load_reason(status, text)
        p.send_error = Some(reason)
        announce("送れなかった。" + reason, true)
        render_comments(app, "")
      }
    }
  })
}

///|
/// 新しいコメントの本文。
fn new_comment_body(sheet : String, range : @core.Range, text : String) -> Json {
  {
    "sheet": Json::string(sheet),
    "range": Json::string(range.to_a1()),
    "text": Json::string(text),
  }
}

///|
/// 続けて書く本文。text が空なら、今の中身を送り直す。
fn send_body(id : String, text : String) -> Json {
  { "id": Json::string(id), "text": Json::string(text) }
}

///|
/// 解決にする（reopen が偽）か、未解決に戻す本文。
fn resolve_body(id : String, reopen : Bool) -> Json {
  { "id": Json::string(id), "reopen": Json::boolean(reopen) }
}

///|
/// 送った結果を読み上げる文。
fn sent_note(c : @comment.Comment) -> (String, Bool) {
  if c.unsent {
    ("Claude Code に届いていない", true)
  } else {
    ("送った", false)
  }
}

///|
/// コメントを開く。別のシートなら、そのシートを開いてから範囲を選ぶ。
fn open_comment(app : App, id : String) -> Unit {
  let p = app.comments
  guard p.book.items.search_by(c => c.id == id) is Some(i) else { return }
  let c = p.book.items[i]
  p.open = true
  p.view = Thread(id)
  p.send_error = None
  let (r0, c0, r1, c1) = (
    c.range.start.row,
    c.range.start.col,
    c.range.end.row,
    c.range.end.col,
  )
  match app.sheet {
    Some(sv) if sv.name == c.sheet => select_range(app, r0, c0, r1, c1)
    _ =>
      match app.names.search(c.sheet) {
        Some(k) => {
          app.select_after_open = Some((r0, c0, r1, c1))
          open_sheet(app, k)
        }
        // 非表示のシートのコメントは、範囲を選ばずにやりとりだけを出す
        None => ()
      }
  }
  render_comments(app, "title")
  schedule(app)
}

///|
/// パネルの DOM から届いた操作。kind と arg は render_comment_panel の説明にある。
fn comment_action(app : App, kind : String, arg : String) -> Unit {
  let p = app.comments
  match kind {
    "toggle" => {
      p.open = !p.open
      render_comments(app, if p.open { "close" } else { "toggle" })
      schedule(app)
    }
    "close" => {
      p.open = false
      render_comments(app, "toggle")
      schedule(app)
    }
    "esc" => focus_editor()
    "open" => open_comment(app, arg)
    "back" => {
      let from = match p.view {
        Thread(id) => "row:" + id
        _ => ""
      }
      p.view = List
      p.send_error = None
      render_comments(app, from)
    }
    "filter" => {
      p.show_resolved = arg == "resolved"
      p.undo = None
      render_comments(app, "seg")
    }
    "this_sheet" => {
      p.this_sheet = !p.this_sheet
      render_comments(app, "this-sheet")
    }
    "new" => {
      // 編集中は受けない（打っている途中の文を確定するか捨てるかを、コメントの操作で決めない）
      if app.editing || app.sheet is None {
        return
      }
      p.open = true
      p.view = New
      p.send_error = None
      render_comments(app, "new-text")
      schedule(app)
    }
    "cancel_new" => {
      p.view = List
      p.send_error = None
      render_comments(app, "", clear="new-text")
      focus_editor()
    }
    "send_new" => {
      guard comment_around(app) is Some(around) else { return }
      send_comment(
        app,
        "/api/comments",
        new_comment_body(around.sheet, around.range, arg),
        NewComment,
        fn(c) {
          p.view = Thread(c.id)
          let (note, loud) = sent_note(c)
          announce(note, loud)
          render_comments(app, "title", clear="new-text")
        },
      )
    }
    "send_reply" =>
      if p.view is Thread(id) {
        send_comment(app, "/api/comment/send", send_body(id, arg), Reply, fn(
          c,
        ) {
          let (note, loud) = sent_note(c)
          announce(note, loud)
          render_comments(app, "reply-text", clear="reply-text")
        })
      }
    "resend" =>
      send_comment(app, "/api/comment/send", send_body(arg, ""), Resend, fn(c) {
        let (note, loud) = sent_note(c)
        announce(note, loud)
        render_comments(app, if c.unsent { "resend" } else { "reply-text" })
      })
    "resolve" => {
      // 解決の後は一覧へ戻り、一覧で次にあった行へ focus を移す
      let ids = match comment_around(app) {
        Some(a) =>
          p.book
          .listed(
            a.names,
            resolved=false,
            sheet?=if p.this_sheet { Some(a.sheet) } else { None },
          )
          .map(c => c.id)
        None => []
      }
      send_comment(
        app,
        "/api/comment/resolve",
        resolve_body(arg, false),
        Reply,
        fn(c) {
          p.undo = Some(c.id)
          p.view = List
          p.show_resolved = false
          let next : String? = match ids.search(c.id) {
            Some(i) =>
              match ids.get(i + 1) {
                Some(n) => Some(n)
                None => if i > 0 { ids.get(i - 1) } else { None }
              }
            None => None
          }
          announce("\{c.range.to_a1()} を解決にした", false)
          render_comments(
            app,
            match next {
              Some(n) => "row:" + n
              None => "undo"
            },
          )
        },
      )
    }
    "reopen" => {
      let from_undo = p.undo == Some(arg)
      send_comment(
        app,
        "/api/comment/resolve",
        resolve_body(arg, true),
        Reply,
        fn(c) {
          p.undo = None
          announce("\{c.range.to_a1()} を未解決に戻した", false)
          if from_undo {
            p.show_resolved = false
            render_comments(app, "row:" + c.id)
          } else {
            render_comments(app, "resolve")
          }
        },
      )
    }
    "undo_close" => {
      p.undo = None
      render_comments(app, "seg")
    }
    "cell" => {
      guard comment_around(app) is Some(a) else { return }
      match p.book.at(a.sheet, a.at.0, a.at.1) {
        [] => ()
        [c] => open_comment(app, c.id)
        _ => {
          p.open = true
          p.view = List
          p.this_sheet = true
          p.show_resolved = false
          render_comments(app, "current")
          schedule(app)
        }
      }
    }
    "reload" => {
      p.load = Loading
      render_comments(app, "")
      load_comments(app)
    }
    _ => ()
  }
}

///|
/// 印の色。格子は明暗で変えない白地なので、ui-design の luma-light の値を写した。
fn mark_color(st : CommentStatus) -> String {
  match st {
    Unsent => "#855716"
    Replied => "#0062bd"
    Waiting | Resolved => "#4d665f"
  }
}

///|
/// 未解決のコメントの範囲の右上の角に三角を描き、開いているコメントの範囲を破線で囲む。draw_selection の前に呼ぶ。
fn draw_comment_marks(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  let corners = app.comments.book.corners(sv.name)
  let open = app.comments.thread().filter(c => c.sheet == sv.name)
  if corners.is_empty() && open is None {
    return
  }
  clip_begin(app.ctx, gutter_w, gutter_h, vw - gutter_w, vh - gutter_h)
  for k in corners {
    let (x, y, w, h) = cell_rect(sv, k.0, k.1)
    // 非表示の行か列にある角は描かない
    if w <= 0.0 || h <= 0.0 {
      continue
    }
    fill_corner(app.ctx, x + w, y, 7.0, mark_color(k.2), k.2 is Waiting)
  }
  match open {
    Some(c) => {
      let pos = scroll_pos()
      let x0 = col_x(sv, c.range.start.col, pos[0])
      let y0 = row_y(sv, c.range.start.row, pos[1])
      let x1 = col_x(sv, c.range.end.col + 1, pos[0])
      let y1 = row_y(sv, c.range.end.row + 1, pos[1])
      stroke_dashed(
        app.ctx,
        x0 + 1.0,
        y0 + 1.0,
        x1 - x0 - 2.0,
        y1 - y0 - 2.0,
        mark_color(comment_status(c)),
      )
    }
    None => ()
  }
  clip_end(app.ctx)
}
