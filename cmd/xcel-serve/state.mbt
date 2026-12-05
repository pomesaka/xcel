///|
/// サーバーが持つブックと、SSE でつないでいる画面。
/// FIXME: 保存を足すときは、読んだ @xlsx.Book（解釈しない部品を持つ）を持ち、その save で書く。今は workbook だけを持つ
/// 非同期の実行は 1 本のスレッドで順に進むので、書き換えと配信の間に、ほかの要求は割り込まない。
priv struct State {
  /// 画面の上の帯に出すファイル名。
  file : String
  book : @core.Workbook
  calc : @calc.Calc
  colors : @core.ColorContext
  /// シートの名前から、条件付き書式の表と式の評価器。初めて塊を取ったときに作る。
  cf : Map[String, (@core.CfPlan, @core.CfEvaluator)]
  listeners : Array[@http.ServerConnection]
}

///|
/// ブックを再計算してから持つ。today は TODAY() の日（1900 年基準のシリアル値）。
/// FIXME: today は起動したときに決める。日をまたいで動かし続けると TODAY() が前の日のまま。
fn State::new(file : String, book : @core.Workbook, today : Int32) -> State {
  let calc = @calc.Calc::new(book, today~)
  let _ = calc.recalc_missing()
  { file, book, calc, colors: office_colors(), cf: Map([]), listeners: [], }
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
/// GET /api/book の中身。非表示のシートも返し、画面がタブに出すかを決める。
fn State::book_json(self : State) -> Json {
  let sheets : Array[Json] = []
  for s in self.book.sheets() {
    sheets.push({
      "name": Json::string(s.name()),
      "hidden": Json::boolean(!(s.visibility() is Visible)),
    })
  }
  { "file": Json::string(self.file), "sheets": Json::array(sheets) }
}

///|
/// シートの塊 (r, c) のセル。r と c は塊の番号で、範囲の外なら None。
fn State::chunk_json(
  self : State,
  sheet : @core.Sheet,
  r : Int32,
  c : Int32,
) -> Json? {
  guard chunk_range(r, c) is Some(range) else { return None }
  let cf = match self.cf.get(sheet.name()) {
    Some(p) => p
    None => {
      let p = (@core.CfPlan::new(sheet), self.calc.cf_evaluator(sheet.name()))
      self.cf.set(sheet.name(), p)
      p
    }
  }
  Some(
    @view.grid_chunk(
      self.book,
      sheet,
      range,
      self.colors,
      if cf.0.is_empty() {
        None
      } else {
        Some(cf)
      },
    ),
  )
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
/// セルを 1 つ書き換えて再計算し、変わったセルを change で流す。返すのは流した data と同じ JSON。
/// 値は数に読めれば数、空なら空、ほかは文字として書く（式は書けない）。ファイルにはまだ保存しない。
async fn State::set(
  self : State,
  sheet_name : String,
  a1 : String,
  text : String,
) -> Result[String, String] {
  let at = match @core.CellRef::parse(a1) {
    Some(at) => at
    None => return Err("セルの番地が読めない: " + a1)
  }
  guard self.book.sheet(sheet_name) is Some(sheet) else {
    return Err("シートが無い: " + sheet_name)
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
  let report = match
    self.calc.set_cell(sheet.name(), at, { value, formula: None, style, }) {
    Ok(r) => r
    Err(e) => return Err("書き込めない: " + @debug.to_string(e))
  }
  let cells : Array[Json] = []
  let push = fn(s : @core.Sheet, at : @core.CellRef) {
    let shown = match @view.cell_view(self.book, s, at) {
      Some(v) => v.text
      None => ""
    }
    cells.push({
      "row": Json::number(at.row.to_double()),
      "col": Json::number(at.col.to_double()),
      "text": Json::string(shown),
    })
  }
  push(sheet, at)
  for k in report.changed {
    if k.sheet == sheet.name() && k.at != at {
      push(sheet, k.at)
    }
  }
  // cells は書いたシートの変わったセル。POST の返事を読む人（curl、エージェント）向けで、
  // 画面は change が届くと今のシートの塊を全部取り直す（条件付き書式の塗りは cells から決められない）。
  let data : Json = {
    "sheet": Json::string(sheet.name()),
    "cells": Json::array(cells),
  }
  self.broadcast("event: change\ndata: " + data.stringify() + "\n\n")
  Ok(data.stringify())
}

///|
/// テーマの色の既定（Office の 2013 以降の配色）。
/// FIXME: ブックの theme1.xml を読む（src/xlsx の担当）。読むまでは、既定と違うテーマのブックで色がずれる。
fn office_colors() -> @core.ColorContext {
  {
    theme: [
      0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000,
      0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72,
    ],
    indexed: None,
  }
}
