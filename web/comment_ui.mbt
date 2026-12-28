///|
/// コメントのパネルを画面につなぐ。サーバーとのやりとり、操作、格子の印。
/// 状態と DOM に渡す形は comment_panel.mbt、DOM は dom_comments.mbt にある。

///|
/// パネルの外の、画面の今の状態。シートを開く前は None。
fn comment_around(app : App) -> Around? {
  guard app.sheet is Some(sv) else { return None }
  let m = app.range(sv)
  Some({
    names: app.tabs.names,
    sheet: sv.name,
    at: app.sel.cursor,
    range: { start: { row: m.r0, col: m.c0, }, end: { row: m.r1, col: m.c1, }, },
    today: today_iso(),
    connected: app.notices.connected(),
    file: app.book.file,
  })
}

///|
/// パネル、帯のコメントの入口、セルの横の書く枠を描き直す。focus は描いた後に focus を移す先（render_comment_panel の説明）、
/// clear は描いた後に空にする書く欄（"new-text" か "reply-text"、無ければ空）。
fn render_comments(app : App, focus : String, clear~ : String = "") -> Unit {
  guard comment_around(app) is Some(around) else {
    // シートを開く前は描けない。閉じることになったなら隠すだけはする
    if app.side != Comments {
      hide_comment_panel()
    }
    return
  }
  render_comment_panel(
    app.comments.model(around, open=app.side is Comments).stringify(),
    focus,
    clear,
  )
  ask_used(app)
}

///|
/// 開いているやりとりのシートの使っている範囲の写しが無ければ、GET /api/region で取り、届いたら描き直す。
/// 届くまでは、シート名の無い番地を押せる片にしない。
fn ask_used(app : App) -> Unit {
  let p = app.comments
  guard app.side is Comments &&
    p.thread() is Some(c) &&
    !p.used.contains(c.sheet) &&
    !p.asking_used.contains(c.sheet) else {
    return
  }
  let sheet = c.sheet
  p.asking_used[sheet] = ()
  fetch_text(@view.Route::Region, [("name", sheet), ("at", "A1")], app.token, fn(
    status,
    body,
  ) {
    p.asking_used.remove(sheet)
    guard status == 200 else { return }
    let j = @json.parse(body) catch { _ => return }
    p.used[sheet] = str(field(j, "used")).bind(a => @core.Range::parse(a))
    render_comments(app, "")
  })
}

///|
/// コメントの全部を読み直す。最初と、つなぎ直したときと、行を挿入か削除したとき（サーバーが範囲をずらす）。
fn load_comments(app : App) -> Unit {
  fetch_text(@view.Route::Comments, [], app.token, fn(status, body) {
    let p = app.comments
    if status != 200 {
      p.load = Failed(load_reason(status, body))
      render_comments(app, "")
      return
    }
    let j = @json.parse(body) catch { _ => Json::null() }
    // 形が違うか、読めないコメントがあれば、読めなかったと出す（壊れた返事を「コメントはまだ無い」と見せない）
    let bad = p.book.reset(j)
    p.load = if !(j is Object({ "comments": Array(_), .. })) || bad > 0 {
      Failed(
        "コメントを読めなかった。xcel-serve と画面を同じ版でビルドし直してから、読み込み直す",
      )
    } else {
      Loaded
    }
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
  match @view.error_of_reply(j) {
    Some(msg) => msg
    None =>
      "xcel-serve が \{status} を返した。xcel-serve と画面を同じ版でビルドし直す"
  }
}

///|
/// {"comment": {...}} の形（SSE の event: comment の data と、コメントの書き込みの返事）から、変わったコメントを読む。
/// 読めなければ None（今の中身を残す）。
fn read_comment_reply(data : String) -> @comment.Comment? {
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
  if newly_replied(before, comment_status(c)) {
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
  op : @view.CommentOp,
  body : Json,
  sending : Sending,
  done : (@comment.Comment) -> Unit,
) -> Unit {
  let p = app.comments
  guard p.sending is None else { return }
  p.sending = Some(sending)
  p.send_error = None
  render_comments(app, "")
  app.post(@view.Route::Comment(op), body.stringify(), fn(status, text) {
    p.sending = None
    let c = if status == 200 { read_comment_reply(text) } else { None }
    match c {
      Some(c) => {
        p.book.put(c)
        done(c)
        schedule(app)
      }
      None => {
        let reason = load_reason(status, text)
        p.send_error = Some((sending, reason))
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
  // by: human で、サーバーは Claude の返事を待っていたコメントの解決を Claude へ知らせる（CLI と道具は省く）
  { "id": Json::string(id), "reopen": Json::boolean(reopen), "by": "human" }
}

///|
/// 送った結果を読み上げる文。
fn sent_note(c : @comment.Comment) -> (String, Bool) {
  if comment_status(c) is Unsent {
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
  set_side(app, Comments)
  p.show(Thread(id), reply_text())
  p.send_error = None
  match app.sheet {
    Some(sv) if sv.name == c.sheet => select_range(app, c.range)
    _ =>
      match app.tabs.names.search(c.sheet) {
        Some(k) => {
          app.select_after_open = Some({ sel: c.range, flash: None, })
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
  guard CommentAction::parse(kind, arg) is Some(action) else { return }
  // 開いているやりとりの範囲の破線と、パネルの開け閉めで変わる格子の幅を描き直す
  schedule(app)
  let p = app.comments
  let from_undo = p.undo.map(u => u.id)
  if !keeps_undo(action, from_undo) {
    p.undo = None
  }
  match action {
    Toggle => {
      let open = !(app.side is Comments)
      set_side(app, if open { Comments } else { Closed })
      render_comments(app, if open { "close" } else { "toggle" })
      schedule(app)
    }
    Close => {
      set_side(app, Closed)
      render_comments(app, "toggle")
      schedule(app)
    }
    Esc => focus_editor()
    Open(id) => open_comment(app, id)
    Go(target) => go_in_book(app, target, flash=false)
    GoChanged(target) => go_in_book(app, target, flash=true)
    Back => {
      let from = match p.view {
        Thread(id) => "row:" + id
        _ => ""
      }
      p.show(List, reply_text())
      p.send_error = None
      render_comments(app, from)
    }
    Filter(resolved~) => {
      p.show_resolved = resolved
      p.undo = None
      render_comments(app, "seg")
    }
    ThisSheet => {
      p.this_sheet = !p.this_sheet
      render_comments(app, "this-sheet")
    }
    New(draft) => {
      guard comment_around(app) is Some(around) else { return }
      // 開いているやりとりと同じ範囲なら、2 件目を書く枠でなく、そのやりとりの「続けて書く」へ移る
      if app.side is Comments &&
        p.thread_at(around.sheet, around.range) is Some(_) &&
        p.compose is None {
        render_comments(app, "reply-text")
        return
      }
      open_compose_here(app, draft)
    }
    CloseCompose(draft~, to_grid~) => {
      guard p.close_compose(draft) else { return }
      render_comments(app, "")
      if to_grid {
        // 開く前に focus のあった所へ戻す（無くなっていれば格子）
        compose_focus_back()
      }
      schedule(app)
    }
    SendNew(text) => {
      guard p.compose is Some(at) else { return }
      send_comment(
        app,
        Add,
        new_comment_body(at.sheet, at.range, text),
        NewComment,
        fn(c) {
          // 送れたら枠を閉じ、そのやりとりをパネルに開いて、返事をそこに出す（返事を読むたびに開き直さなくてよいように）。
          // focus は格子へ戻し、パネルには移さない（続けてほかのセルに書けるように）。狭い幅では開かない（open_sent）。
          // 送れたことはセルの角の印とパネルで見えるので、画面には足さず読み上げだけにする
          p.compose_sent(at)
          let opened = p.open_sent(c.id, reply_text(), narrow=narrow_screen())
          if opened {
            set_side(app, Comments)
          }
          let (note, loud) = sent_note(c)
          announce(note, loud)
          render_comments(app, "", clear="new-text")
          focus_editor()
          // パネルが開いて格子が狭くなり、送った範囲がパネルの下に隠れたら、見える所まで動かす
          if opened && app.sheet is Some(sv) && sv.name == at.sheet {
            show_range(app, sv, at.range)
          }
        },
      )
    }
    SendReply(text) =>
      if p.view is Thread(id) {
        send_comment(app, Send, send_body(id, text), Reply, fn(c) {
          p.reply_sent(id)
          let (note, loud) = sent_note(c)
          announce(note, loud)
          // 送っている間にほかのやりとりへ移っていたら、欄（今はそのやりとりの書きかけ）を空にせず、focus も動かさない。
          // セルの横の書く枠を開いていたら、そこで打っている文から focus を奪わない
          if p.view == Thread(id) {
            render_comments(
              app,
              if p.compose is None {
                "reply-text"
              } else {
                ""
              },
              clear="reply-text",
            )
          } else {
            render_comments(app, "")
          }
        })
      }
    Resend(id) =>
      send_comment(app, Send, send_body(id, ""), Resend, fn(c) {
        let (note, loud) = sent_note(c)
        announce(note, loud)
        render_comments(
          app,
          if comment_status(c) is Unsent {
            "resend"
          } else {
            "reply-text"
          },
        )
      })
    ResolveIt(id) => {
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
      send_comment(app, Resolve, resolve_body(id, false), Resolve, fn(c) {
        p.undo = Some({ id: c.id, shown_at: now(), })
        set_timeout(UNDO_SHOWN_MS, fn() {
          let next = undo_at(p.undo, now())
          if next is None && p.undo is Some(_) {
            p.undo = None
            render_comments(app, "")
          }
        })
        p.show(List, reply_text())
        p.show_resolved = false
        let next = next_after(ids, c.id)
        announce("\{c.range.to_a1()} を解決にした", false)
        render_comments(
          app,
          match next {
            Some(n) => "row:" + n
            None => "undo"
          },
        )
      })
    }
    Reopen(id) => {
      let from_undo = from_undo == Some(id)
      send_comment(app, Resolve, resolve_body(id, true), Resolve, fn(c) {
        p.undo = None
        announce("\{c.range.to_a1()} を未解決に戻した", false)
        if from_undo {
          p.show_resolved = false
          render_comments(app, "row:" + c.id)
        } else {
          render_comments(app, "resolve")
        }
      })
    }
    UndoClose => {
      p.undo = None
      render_comments(app, "seg")
    }
    Cell => {
      guard comment_around(app) is Some(a) else { return }
      match p.book.at(a.sheet, a.at.row, a.at.col) {
        // コメントの無いセルでは、数式バーのボタンは選んでいる範囲に書く入口
        [] => open_compose_here(app, "")
        [c] => open_comment(app, c.id)
        _ => {
          set_side(app, Comments)
          p.show(List, reply_text())
          p.this_sheet = true
          p.show_resolved = false
          render_comments(app, "current")
          schedule(app)
        }
      }
    }
    Reload => {
      p.load = Loading
      render_comments(app, "")
      load_comments(app)
    }
  }
}

///|
/// 選んでいる範囲の横に書く枠を開く。draft は開いている枠の書きかけで、閉じて範囲ごとに残してから開き直す。
fn open_compose_here(app : App, draft : String) -> Unit {
  let p = app.comments
  // 編集中は受けない（打っている途中の文を確定するか捨てるかを、コメントの操作で決めない）
  if app.is_editing() || p.sending is Some(NewComment) {
    return
  }
  guard comment_around(app) is Some(around) else { return }
  p.close_compose(draft) |> ignore
  p.open_compose({ sheet: around.sheet, range: around.range, })
  render_comments(app, "new-text")
  schedule(app)
}

///|
/// セルの横の書く枠を置き直す（draw の終わりに呼ぶ。格子の動き、パネルの開け閉め、窓の大きさで変わるため）。
/// 選んでいる範囲が枠の宛先と変わったら（Tab で枠を出て矢印で動いた、タブを替えた）、書きかけを残して閉じる。
fn render_compose_anchor(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  let p = app.comments
  guard p.compose is Some(at) else {
    place_compose("{\"open\":false}")
    return
  }
  if comment_around(app) is Some(a) &&
    (a.sheet != at.sheet || a.range != at.range) &&
    p.close_compose(compose_text()) {
    render_comments(app, "")
    place_compose("{\"open\":false}")
    return
  }
  let r = at.range
  let pos = scroll_pos()
  let x0 = col_x(sv, r.start.col, pos[0])
  let x1 = col_x(sv, r.end.col + 1, pos[0])
  let y0 = row_y(sv, r.start.row, pos[1])
  let y1 = row_y(sv, r.end.row + 1, pos[1])
  let (cx, cy) = clip_origin(sv, r.start.row, r.start.col)
  let (l, t) = (if x0 > cx { x0 } else { cx }, if y0 > cy { y0 } else { cy })
  let (rr, bb) = (if x1 < vw { x1 } else { vw }, if y1 < vh { y1 } else { vh })
  let seen = rr > l && bb > t && at.sheet == sv.name
  place_compose(
    (
      {
        "open": Json::boolean(true),
        "x": Json::number(l),
        "y": Json::number(t),
        "w": Json::number(rr - l),
        "h": Json::number(bb - t),
        "seen": Json::boolean(seen),
        // 上の端は列の見出しの下で止める
        "top": Json::number(gutter_h),
      } : Json).stringify(),
  )
}

///|
/// ブックの中の行き先 target（link_target の `#` を除いた形）へ移る。返事の文の番地と変えた範囲の片が押されたとき。
/// flash なら移った先を光らせる（変えた範囲。どこが変わったかを目で追えるように）。
fn go_in_book(app : App, target : String, flash~ : Bool) -> Unit {
  guard @view.link_target("#" + target) is InBook(sheet~, range~) else {
    return
  }
  // エージェントの変更の一覧から移るのと同じく、狭い幅では下から出るシートが移った先を覆うので閉じ、
  // 格子をキーで続けて動かせるよう focus を editor へ移す
  if narrow_screen() {
    set_side(app, Closed)
  }
  focus_editor()
  let failed = go_to_link(app, sheet, range, flash~)
  if failed != "" {
    app.notify(n => n.move_refused(failed))
  }
}

///|
/// 印の色の token。格子は明暗で変えない白地なので、明のテーマの値を grid_theme_color で読む。
fn mark_color(st : CommentStatus) -> String {
  grid_theme_color(
    match st {
      Unsent => "--warning"
      Replied => "--info"
      Waiting | Resolved => "--reading-secondary"
    },
  )
}

///|
/// セル (r, c) を描くときに切る範囲の左上。スクロールする側のセルは、固定した行と列の下に隠れる所を描かない
/// （draw_selection と同じ決め方）。
fn clip_origin(sv : SheetView, r : Int32, c : Int32) -> (Double, Double) {
  (
    gutter_w +
    (if c >= sv.freeze_cols { sv.cols.start(sv.freeze_cols) } else { 0.0 }),
    gutter_h +
    (if r >= sv.freeze_rows { sv.rows.start(sv.freeze_rows) } else { 0.0 }),
  )
}

///|
/// 開いているコメントの範囲を破線で囲む。draw_selection の前に呼ぶ。
/// FIXME: 固定した行か列をまたぐ範囲の破線は、draw_selection と同じく、固定の側とずれた 1 つの長方形で描く
fn draw_comment_marks(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  match app.comments.thread() {
    Some(c) if app.side is Comments && c.sheet == sv.name => {
      let pos = scroll_pos()
      let x0 = col_x(sv, c.range.start.col, pos[0])
      let y0 = row_y(sv, c.range.start.row, pos[1])
      let x1 = col_x(sv, c.range.end.col + 1, pos[0])
      let y1 = row_y(sv, c.range.end.row + 1, pos[1])
      let (cx, cy) = clip_origin(sv, c.range.start.row, c.range.start.col)
      clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
      stroke_dashed(
        app.ctx,
        x0 + 1.0,
        y0 + 1.0,
        x1 - x0 - 2.0,
        y1 - y0 - 2.0,
        mark_color(comment_status(c)),
      )
      clip_end(app.ctx)
    }
    _ => ()
  }
}

///|
/// 未解決のコメントの範囲の左上のセルの角に印を描く（右上の三角は xlsx のメモの印）。draw_selection の後に呼ぶ。
fn draw_comment_corners(
  app : App,
  sv : SheetView,
  vw : Double,
  vh : Double,
) -> Unit {
  for k in app.comments.book.corners(sv.name) {
    let (x, y, w, h) = cell_rect(sv, k.0, k.1)
    // 非表示の行か列にある角は描かない
    if w <= 0.0 || h <= 0.0 {
      continue
    }
    let (cx, cy) = clip_origin(sv, k.0, k.1)
    clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
    fill_comment_corner(app.ctx, x, y, h, mark_color(k.2), k.2 is Waiting)
    clip_end(app.ctx)
  }
}
