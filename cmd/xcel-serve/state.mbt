///|
/// サーバーが持つブックと、SSE でつないでいる画面。
/// 非同期の実行は 1 本のスレッドで順に進むので、書き換えと配信の間に、ほかの要求は割り込まない。
priv struct State {
  book : @core.Workbook
  listeners : Array[@http.ServerConnection]
}

///|
fn State::new(book : @core.Workbook) -> State {
  { book, listeners: [], }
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
    conn.write(@utf8.encode(": beat\n\n")) catch {
      _ => break
    }
    conn.flush_partial_data()
  }
}

///|
/// セルを 1 つ書き換え、つないでいる画面へ change を流す。返すのは流した data と同じ JSON。
async fn State::set(
  self : State,
  a1 : String,
  text : String,
) -> Result[String, String] {
  let at = match @core.CellRef::parse(a1) {
    Some(at) => at
    None => return Err("セルの番地が読めない: " + a1)
  }
  guard self.book.sheet_at(0) is Some(sheet) else {
    return Err("シートが無い")
  }
  let style = match sheet.get(at) {
    Some(c) => c.style
    None => 0
  }
  let value : @core.Value = match
    (Some(@string.parse_double(text)) catch { _ => None }) {
    Some(n) => Number(n)
    None => if text == "" { Empty } else { Text(text) }
  }
  match sheet.set(at, { value, formula: None, style, }) {
    Ok(_) => ()
    Err(e) => return Err("書き込めない: " + @debug.to_string(e))
  }
  let shown = match @view.cell_view(self.book, sheet, at) {
    Some(v) => v.text
    None => ""
  }
  let data : Json = {
    "row": Json::number(at.row.to_double()),
    "col": Json::number(at.col.to_double()),
    "text": Json::string(shown),
  }
  let line = "event: change\ndata: " + data.stringify() + "\n\n"
  for c in self.listeners {
    c.write(@utf8.encode(line)) catch {
      _ => continue
    }
    c.flush_partial_data()
  }
  Ok(data.stringify())
}

///|
/// テーマの色の既定（Office の 2013 以降の配色）。xlsx の担当の theme1.xml の読み込みが入るまでの仮。
fn demo_colors() -> @core.ColorContext {
  {
    theme: [
      0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000,
      0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72,
    ],
    indexed: None,
  }
}

///|
/// 試作用のブック。WBS に似せて、左に見出しとタスクの列、右に日ごとのガントの塗りを置く。
/// 列の幅、行の高さ、固定した行と列も入れる。XCEL_DEMO_DENSE=1 なら、全部のセルに文字を入れる（いちばん重い場合）。
fn demo_book(rows : Int32, cols : Int32) -> @core.Workbook {
  let wb = @core.Workbook::new()
  let st = wb.styles
  st.fonts.push({ bold: true, italic: false, color: None, })
  st.fills.push(Solid(Rgb(0xDDEBF7)))
  st.fills.push(Solid(Theme(4, 0.4)))
  st.cell_formats.push({ num_fmt_id: 0, font_id: 1, fill_id: 2, }) // 1: 見出し
  st.cell_formats.push({ num_fmt_id: 0, font_id: 0, fill_id: 3, }) // 2: ガントの塗り
  st.cell_formats.push({ num_fmt_id: 14, font_id: 0, fill_id: 0, }) // 3: 日付
  let s = @core.Sheet::new("WBS")
  let dense = @env.get_env_var("XCEL_DEMO_DENSE") == Some("1")
  let set = fn(r : Int32, c : Int32, v : @core.Value, style : Int32) {
    s.set({ row: r, col: c, }, { value: v, formula: None, style, }).unwrap()
  }
  let heads = ["No", "タスク", "担当", "開始", "終了", "進捗"]
  for c, h in heads {
    set(0, c, Text(h), 1)
  }
  for c in heads.length()..<cols {
    set(0, c, Number((45292 + c - heads.length()).to_double()), 1)
  }
  for r in 1..<rows {
    let start = r * 7 % (cols - heads.length() - 10)
    set(r, 0, Number(r.to_double()), 0)
    set(
      r,
      1,
      Text((if r % 5 == 0 { "" } else { "\u{3000}" }) + "タスク \{r}"),
      0,
    )
    set(r, 2, Text("担当\{r % 9}"), 0)
    set(r, 3, Number((45292 + start).to_double()), 3)
    set(r, 4, Number((45292 + start + 8).to_double()), 3)
    set(r, 5, Number((r % 100).to_double() / 100.0), 0)
    for c in heads.length()..<cols {
      let d = c - heads.length()
      if dense {
        set(
          r,
          c,
          Text("R\{r}C\{c}"),
          if d >= start && d < start + 8 {
            2
          } else {
            0
          },
        )
      } else if d >= start && d < start + 8 {
        set(r, c, Empty, 2)
      }
    }
  }
  s
  .add_columns({
    min: 0,
    max: 0,
    width: Some(5.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .add_columns({
    min: 1,
    max: 1,
    width: Some(28.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .add_columns({
    min: 6,
    max: cols - 1,
    width: Some(4.0),
    hidden: false,
    style: None,
    outline_level: 0,
    collapsed: false,
  })
  .unwrap()
  s
  .set_row_info(
    0,
    Some({
      height: Some(30.0),
      hidden: false,
      style: None,
      outline_level: 0,
      collapsed: false,
    }),
  )
  .unwrap()
  s.set_freeze(Some({ rows: 1, cols: 2, })).unwrap()
  let _ = wb.add_sheet(s)
  wb
}
