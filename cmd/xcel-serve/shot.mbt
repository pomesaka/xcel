///|
/// xcel shot の撮影の印（@view の shot.mbt の流れ）。CLI がトークンで印を作り、headless の Chrome で開いた撮影のページは、
/// 印の id をトークンの代わりに使う。
/// WHY トークンを渡さず印にする: Chrome の起動の引数は ps に見える。見える id で読めるのは、撮るシートの形と塊だけにする。
/// 印は撮影のページが結果を返すか 60 秒たつまで効き、その間は同じ機械のほかのプロセスも、ps の id で撮るシートを読める。

///|
/// 印の寿命（ミリ秒）。CLI が待つ 30 秒より長くし、待っている間に消えないようにする。
let shot_ttl_ms : UInt64 = 60000

///|
/// 撮影のページが、印で通れる口。撮るシートの形と塊を読み、何を描くかを読み、結果を返すだけ。書く口と SSE（つないだまま
/// 終わらず、headless の Chrome が止まらない）は入れない。sheet は要求のクエリの name で、形と塊は撮るシートのものだけを通す。
fn shot_route_allowed(
  route : @view.Route,
  spec : @view.ShotSpec,
  sheet : String?,
) -> Bool {
  match route {
    Sheet | Cells => sheet == Some(spec.sheet)
    Shot(Spec) | Shot(Done) => true
    _ => false
  }
}

///|
/// 1 回の撮影。
priv struct ShotTicket {
  spec : @view.ShotSpec
  made_at : UInt64
  /// 撮影のページが返した結果。返したら、印ではどの口も通れない
  mut outcome : @view.ShotOutcome?
}

///|
/// 撮影の印の置き場。時刻は引数で受け、テストが期限の境を確かめられるようにする。
priv struct ShotTickets {
  tickets : Map[String, ShotTicket]
}

///|
fn ShotTickets::new() -> ShotTickets {
  { tickets: Map([]), }
}

///|
/// 期限の過ぎた印を捨てる。
fn ShotTickets::sweep(self : ShotTickets, now : UInt64) -> Unit {
  let old = []
  for id, t in self.tickets {
    if now >= t.made_at + shot_ttl_ms {
      old.push(id)
    }
  }
  for id in old {
    self.tickets.remove(id)
  }
}

///|
/// 印を作る。spec の id が印の id になる。
fn ShotTickets::open(
  self : ShotTickets,
  spec : @view.ShotSpec,
  now : UInt64,
) -> Unit {
  self.sweep(now)
  self.tickets[spec.id] = { spec, made_at: now, outcome: None, }
}

///|
/// 印 id で口 route を通すか。sheet は要求のクエリの name。通すなら撮る中身。期限が過ぎた、結果を返した後、
/// 撮影のページの口でない、撮るシートでないときは None。
fn ShotTickets::admit(
  self : ShotTickets,
  id : String,
  route : @view.Route,
  sheet : String?,
  now : UInt64,
) -> @view.ShotSpec? {
  self.sweep(now)
  guard self.tickets.get(id) is Some(t) &&
    t.outcome is None &&
    shot_route_allowed(route, t.spec, sheet) else {
    return None
  }
  Some(t.spec)
}

///|
/// 撮影のページの結果を受ける。受けられなければ false（印が無いか、もう受けた）。
fn ShotTickets::finish(
  self : ShotTickets,
  id : String,
  outcome : @view.ShotOutcome,
  now : UInt64,
) -> Bool {
  self.sweep(now)
  guard self.tickets.get(id) is Some(t) && t.outcome is None else {
    return false
  }
  t.outcome = Some(outcome)
  true
}

///|
/// CLI が結果を受け取る。届いていれば印を消して返す。
fn ShotTickets::poll(
  self : ShotTickets,
  id : String,
  now : UInt64,
) -> @view.ShotPoll {
  self.sweep(now)
  match self.tickets.get(id) {
    None => Gone
    Some({ outcome: None, .. }) => Pending
    Some({ outcome: Some(o), .. }) => {
      self.tickets.remove(id)
      Finished(o)
    }
  }
}

///|
/// POST /api/shot の本文から、撮る中身か、断る（状態の番号, 理由）を決める。印はまだ作らない（id は呼ぶ側が渡す）。
fn shot_start_reply(
  book : @core.Workbook,
  body : String,
  id : String,
) -> Result[@view.ShotSpec, (Int32, String)] {
  let j = @json.parse(body) catch {
    _ => return Err((400, "本文が JSON でない"))
  }
  let req = match @view.ShotRequest::of_json(j) {
    Ok(r) => r
    Err(m) => return Err((400, m))
  }
  let sheet = match req.sheet {
    Some(n) =>
      match book.sheet(n) {
        Some(s) => s
        None => return Err((404, "シート \{n} が無い"))
      }
    None =>
      match book.sheet_at(0) {
        Some(s) => s
        None => return Err((404, "シートが無い"))
      }
  }
  let range = match req.range {
    Some(text) =>
      match @core.Range::parse(text.to_upper()) {
        Some(r) => Some(r)
        None =>
          return Err(
            (400, "範囲 \{text} を読めない。A1:I30 の形で書く"),
          )
      }
    None => None
  }
  let shape = @view.SheetShape::of_sheet(sheet)
  match @view.shot_plan(shape, range, req.scale) {
    Ok((r, width, height)) =>
      Ok({
        id,
        sheet: shape.name,
        range: r.to_a1(),
        width,
        height,
        scale: req.scale,
      })
    Err(m) => Err((400, m))
  }
}

///|
/// POST /api/shot/done の本文から、印に入れる結果と、本文が読めなかった理由（読めたら None）。
/// 読めない本文も撮影の失敗として結果に入れ、CLI を待ちの上限まで待たせない。
fn shot_done_read(body : String) -> (@view.ShotOutcome, String?) {
  let read = @view.ShotOutcome::of_json(@json.parse(body)) catch {
    _ => Err("本文が JSON でない")
  }
  match read {
    Ok(o) => (o, None)
    Err(m) =>
      (Failed("撮影のページの本文を読めない: \{m}"), Some(m))
  }
}

///|
/// 撮影の口。credential は要求が名乗った文字（トークンか印の id）、by_token はそれがトークンだったか。
/// 印で来た要求は、main の認証で shot_route_allowed の口だけに絞ってある。
async fn handle_shot(
  state : State,
  shots : ShotTickets,
  op : @view.ShotOp,
  conn : @http.ServerConnection,
  credential : String,
  by_token : Bool,
  query : Map[String, String],
) -> Unit {
  let now = @env.now()
  match op {
    Start => {
      guard by_token else { return refuse_shot(conn) }
      guard read_text(conn) is Some(body) else { return }
      guard random_hex(16) is Some(id) else {
        send_json(conn, 500, error_json("乱数を取れない").stringify())
        return
      }
      match shot_start_reply(state.book, body, id) {
        Ok(spec) => {
          shots.open(spec, now)
          send_json(conn, 200, spec.to_json().stringify())
        }
        Err((status, m)) => send_json(conn, status, error_json(m).stringify())
      }
    }
    Spec => {
      guard !by_token &&
        shots.admit(credential, Shot(Spec), None, now) is Some(spec) else {
        return refuse_shot(conn)
      }
      send_json(conn, 200, spec.to_json().stringify())
    }
    Done => {
      guard !by_token else { return refuse_shot(conn) }
      guard read_text(conn) is Some(body) else { return }
      let (outcome, unread) = shot_done_read(body)
      let finished = shots.finish(credential, outcome, now)
      match (unread, finished) {
        (Some(m), _) => send_json(conn, 400, error_json(m).stringify())
        (None, true) => send_json(conn, 200, "{}")
        (None, false) => refuse_shot(conn)
      }
    }
    Result => {
      guard by_token else { return refuse_shot(conn) }
      let id = query.get("id").unwrap_or("")
      send_json(conn, 200, shots.poll(id, now).to_json().stringify())
    }
  }
}

///|
/// 印かトークンの取り違え。印の期限が過ぎたときも同じ。
async fn refuse_shot(conn : @http.ServerConnection) -> Unit {
  send_json(
    conn,
    401,
    error_json(
      "撮影の印が合わない（期限が過ぎたか、使い終わった）",
    ).stringify(),
  )
}

///|
/// 撮影のページの HTML。格子の canvas だけを置き、画面と同じ app.js を読む（app.js が path を見て撮影の入口に分ける）。
/// 帯、パネル、スクロールの面を持たない。秘密を持たないのでトークンを求めない。
let shot_html : String =
  #|<!doctype html>
  #|<html lang="ja">
  #|<head><meta charset="utf-8"><title>xcel shot</title>
  #|<style>html, body { margin: 0; background: #ffffff; } canvas { display: block; }</style>
  #|</head>
  #|<body><canvas id="grid"></canvas><script src="/app.js"></script></body>
  #|</html>
