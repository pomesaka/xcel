///|
/// 元に戻すとやり直すの列（History）と、その 1 歩（Step）。書き込みの返事から歩を作り、戻す本文を作り、
/// 行、列、シートの編集に合わせて歩をずらす。DOM に触れない。

///|
/// 元に戻すの 1 歩。書き込みか書式の変更の 1 回の分で、どちらも変えたセルごとの前と後を持つ。
/// 戻すときは、その種類の口へ、後の中身を期待（expect）として付けて前の中身を送る。ほかで変わったセルはサーバーが戻さない。
priv enum Step {
  /// 値と式の書き込み（POST /api/set の返事の written）。fit は、書いた文字に合わせて伸ばした（POST /api/rows/height の
  /// fit）行で、値と同じ 1 歩で戻す。元に戻すは高さを戻してから値を、やり直すは値を書いてから高さを送る。
  /// fit の行は、書いたセルと同じく行の編集でずらし（shift_lines）、送るときに今の並びの版で本文を組む（fit_body）
  Write(WriteStep)
  /// 書式の変更（POST /api/format の返事の formatted）。
  Format(sheet~ : String, restyled~ : Array[@view.Restyle])
  /// 範囲の移動（⌘X と ⌘V）。持つのは POST /api/move の返事の undo（逆向きの移動の本文）で、戻すときはそのまま送る。
  /// undo は上書きするセルの期待（expect）を持ち、移動の後に変わっていればサーバーが 409 で断る。
  Move(@view.MoveBody)
  /// オートフィルターの条件の変更（▼ のメニュー）。持つのは POST /api/autofilter の返事の before に sheet を足した本文で、
  /// 戻すときはそのまま送る（条件を当て直さず、前の行の隠れを置く）。行の番号を持つので、そのシートの行の編集で捨てる
  Filter(sheet~ : String, body~ : Json)
  /// 並べ替え（▼ のメニューと右クリックのメニュー）。持つのは POST /api/sort の返事の undo（逆の並びの本文）で、戻すときは
  /// そのまま送る。undo の base は並べた後の版で、その後に番地のずれる編集があればサーバーが 409 で断る
  Sort(@view.SortBody)
  /// 行と列の挿入、削除、隠す、大きさ（見出しのメニューとドラッグ）。送る本文の並びを持ち、戻すときは順に送る。
  /// 行の番号を持つので、そのシートのほかの行の編集で捨てる
  Lines(LineStep)
  /// シートの並べ替え（タブのドラッグとメニュー）。from から to へ移した（0 から数えた全部の並びの位置）。戻すときは
  /// 同じ口（POST /api/sheets/move）で from へ送る。シートは名前で指すので、ほかの編集で名前が変われば付け替え、
  /// 消されれば捨てる
  SheetMove(sheet~ : String, from~ : Int32, to~ : Int32)
  /// 行と列の固定（見出しのメニュー）。持つのは POST /api/freeze の返事の undo（前の固定と、今の固定の expect）で、戻すときは
  /// そのまま送る。固定の数は行と列の番号に結び付くので、そのシートの行と列の編集で捨てる
  Freeze(@view.FreezeBody)
}

///|
/// 値と式の書き込みの 1 歩（Step::Write）。組むのは write_step_of_reply だけで、ほかは { ..w, … } で欄を替える。
priv struct WriteStep {
  sheet : String
  written : Array[@view.Written]
  /// written を返した書き込みの版。戻す本文の undoes に入れ、サーバーがその書き込みの前の変更の記録を書き戻す
  version : Int32
  /// 書いた文字に合わせて伸ばした行。伸ばしていなければ空
  fit : Array[RowFit]
}

///|
/// 値の書き込みに合わせて伸ばした 1 行の高さ（Step::Write の fit）。
/// WHY 並びの版で守らない: 行の番号は書いたセルと同じく行の編集でずらすので、いつも今の並びの番号になっている。
/// 並びの版で守ると、ほかのシートの行が動いただけで高さだけが戻らなくなる（並びの版は全シートで 1 つ）。
/// ほかで高さが変わった行は、戻す本文の expect でサーバーが断る。
/// FIXME: Excel で、打った値に合わせて伸びた高さが値と同じ 1 回の元に戻すで戻ることを、Microsoft の文書で確かめていない
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct RowFit {
  row : Int32
  /// 元に戻すで送る大きさ（高さの返事の before。expect は伸ばした後の高さ）。行の番号は row だけが持ち、送るときに
  /// 範囲に組む（fit_body）。番号を 2 か所に持たないので、ずらすのは row だけで済む
  undo : @view.SizeTo
  /// やり直すで送る大きさ（伸ばしたときの本文）
  redo : @view.SizeTo
}

///|
/// 行を伸ばした本文 body の返事 reply から、伸ばした行を読む。伸ばさなかった行（before に無い行と、before が本文と
/// 同じ高さと種類の行）は入れない。
/// WHY 版で決めない: 返事の版は今の版で、待つ間にほかの書き手が書けば、この本文が何も変えなくても上がる。
/// 返事の before は書いた範囲を全部並べるので、同じ高さの書き直しでも空でない
fn row_fits_of_reply(body : @view.SizeBody, reply : Json) -> Array[RowFit] {
  guard field(reply, "before") is Some(Array(items)) && !items.is_empty() else {
    return []
  }
  let list : Map[String, Json] = { "sheet": Json::string(body.sheet) }
  list[@view.size_list_key(Rows)] = Json::array(items)
  guard @view.parse_size_body(Json::object(list), Rows) is Ok(before) else {
    return []
  }
  let out = []
  for b in before.spans {
    for row in b.at..<(b.at + b.count) {
      guard body.spans.search_by(s => s.at <= row && row < s.at + s.count)
        is Some(i) else {
        continue
      }
      let grown = body.spans[i]
      if b.to.size != grown.to.size || b.to.fit != grown.to.fit {
        out.push({ row, undo: b.to, redo: grown.to, })
      }
    }
  }
  out
}

///|
/// 行の編集 edit の後の fit。どれかの行が消えたら None（書いたセルも消えているので、呼ぶ側は歩ごと捨てる）。
fn shift_fits(fits : Array[RowFit], edit : @core.LineEdit) -> Array[RowFit]? {
  let out = []
  for f in fits {
    guard @core.whole_index_after([edit][:], Rows, f.row) is Some(row) else {
      return None
    }
    out.push({ ..f, row, })
  }
  Some(out)
}

///|
/// fit を元に戻す（Undo）かやり直す（Redo）本文。base は今の番地の並びの版（行の番号はその並びの番号）。
fn fit_body(
  sheet : String,
  fits : Array[RowFit],
  r : Revert,
  base : Int32,
) -> @view.SizeBody {
  let sorted = fits.copy()
  sorted.sort_by_key(f => f.row)
  let spans = sorted.map(fn(f) -> @view.SizeSpan {
    let to = match r {
      Undo => f.undo
      Redo => f.redo
    }
    { at: f.row, count: 1, to, }
  })
  { sheet, axis: Rows, spans, base: Some(base), }
}

///|
/// 値と高さの 1 歩を 2 段で送った結果（元に戻すは高さから、やり直すは値から送る）。初めの送りが断られたら次は送らない。
priv enum FitReverted {
  /// 初めの送りが断られた
  Refused
  /// 元に戻すで、高さは戻り、値が断られた
  HeightsOnly
  /// やり直すで、値は書け、高さが断られた。値の返事から作った歩を持つ
  ValueOnly(Step)
  /// 両方が通った。値の返事から作った歩を持つ
  Both(Step)
}

///|
/// 送った結果から、反対の列に積む歩（push）と、元の列に戻す歩（keep）を決める。w は送った歩、layout は取り出したときの
/// 番地の並びの版、same は今の並びがまだ layout と同じか（送っている間に行が動けば、fit の行の番号が古いので、
/// 戻した値の歩に高さを付けない）。
fn FitReverted::lists(
  self : FitReverted,
  w : WriteStep,
  layout : Int32,
  same~ : Bool,
) -> (Array[Step], Array[Step]) {
  match self {
    Refused => ([], [Write(w)])
    HeightsOnly =>
      (
        [Lines(fit_line_step(w.sheet, w.fit, layout))],
        [Write({ ..w, fit: [], })],
      )
    ValueOnly(back) => ([back], [])
    Both(Write(b)) if same => ([Write({ ..b, fit: w.fit, })], [])
    Both(back) => ([back], [])
  }
}

///|
/// 値を戻せず高さだけを戻したときに、やり直すの列に積む高さだけの歩。layout は今の番地の並びの版。
fn fit_line_step(
  sheet : String,
  fits : Array[RowFit],
  layout : Int32,
) -> LineStep {
  let body = (r : Revert) => {
    [(@view.Route::Size(Rows), fit_body(sheet, fits, r, layout).to_json())]
  }
  { sheet, undo: body(Undo), redo: body(Redo), layout, }
}

///|
/// POST /api/set の返事から書き込みの 1 歩を作る。1 つも書いていなければ None。
/// 読めない返事は、帯に skipped_text が読めなかったと出す。
fn write_step_of_reply(reply : Json) -> WriteStep? {
  guard @view.SetReply::of_json(reply) is Ok(r) && !r.written.is_empty() else {
    return None
  }
  Some({ sheet: r.sheet, written: r.written, version: r.version, fit: [], })
}

///|
/// 行と列の 1 歩。undo と redo は (口, 本文) の並び。本文の base は、作った返事の版か、戻した返事の版。
priv struct LineStep {
  sheet : String
  undo : Array[(@view.Route, Json)]
  redo : Array[(@view.Route, Json)]
  /// 本文の番地の並びの版（番地のずれる編集の版）。挿入と削除は作った（か戻した）返事の版、隠すと大きさは作ったときに知っていた最後の
  /// 番地のずれる編集の版（App の layout.version）。pop_sendable が、今の並びと同じかをこれで見る
  layout : Int32
}

///|
/// 本文の sheet と base を替える。
fn with_sheet_base(body : Json, sheet : String, base : Int32) -> Json {
  guard body is Object(o) else { return body }
  let o = o.copy()
  o["sheet"] = Json::string(sheet)
  o["base"] = Json::number(base.to_double())
  Json::object(o)
}

///|
/// 行と列の口の返事。送った口で読む型が決まる。
priv enum LineReply {
  /// 行と列の挿入と削除、セルの挿入と削除
  Edited(@view.LinesReply)
  Hid(@view.HiddenReply)
  Sized(@view.SizeReply)
}

///|
/// route に送った返事を読む。読めなければ Err（帯に unread_reply_text で出す）。
fn LineReply::read(
  route : @view.Route,
  reply : Json,
) -> Result[LineReply, String] {
  match route {
    Size(_) => @view.SizeReply::of_json(reply).map(r => Sized(r))
    Hidden(_) => @view.HiddenReply::of_json(reply).map(r => Hid(r))
    Lines(_, _) | ShiftCells(_) =>
      @view.LinesReply::of_json(reply).map(r => Edited(r))
    other => Err("行と列の口でない（\{other.path()}）")
  }
}

///|
fn LineReply::version(self : LineReply) -> Int32 {
  match self {
    Edited(r) => r.version
    Hid(r) => r.version
    Sized(r) => r.version
  }
}

///|
fn LineReply::sheet(self : LineReply) -> String {
  match self {
    Edited(r) => r.sheet
    Hid(r) => r.sheet
    Sized(r) => r.sheet
  }
}

///|
/// 元に戻す (口, 本文) の並び。挿入と削除は返事の undo を逆の口へ（削除の undo は deleted を持ち、サーバーの控えで消えたものを
/// 書き戻す）、隠すは before を 1 つずつ、大きさは before を範囲の並びにした 1 つの本文にする。
/// 戻せない削除（undo が null）と before の無い返事は空。
fn LineReply::undo(self : LineReply) -> Array[(@view.Route, Json)] {
  match self {
    Edited(r) =>
      match r.undo {
        Some(u) => [(@view.line_route(u.edit), u.to_json())]
        None => []
      }
    Hid(r) =>
      r.undo_bodies().map(b => (@view.Route::Hidden(r.axis), b.to_json()))
    Sized(r) =>
      match r.undo_body() {
        Some(b) => [(@view.Route::Size(r.axis), b.to_json())]
        None => []
      }
  }
}

///|
/// 行と列の口の返事から 1 歩を作る。route は送った口、body は送った本文。
/// 戻せない削除と、何も変わらなかった（版が本文の base から上がらない）ときは None。layout は、隠すと大きさの歩の
/// 並びの版（LineStep）。挿入と削除の歩の並びの版は、返事の版。
fn line_step_of_reply(
  route : @view.Route,
  body : Json,
  reply : LineReply,
  layout~ : Int32 = 0,
) -> LineStep? {
  let made = reply.version()
  let sheet = reply.sheet()
  // 本文の base（読んだ版）から版が上がっていなければ、何も変えていない。返事の before は書いた範囲を全部並べるので、
  // 同じ大きさの書き直しでも空でなく、歩を積むと何も戻らない ⌘Z が 1 回挟まる
  if field(body, "base") is Some(Number(b, ..)) && b.to_int() == made {
    return None
  }
  let undo = reply.undo()
  if undo.is_empty() {
    return None
  }
  let layout = if reply is Edited(_) { made } else { layout }
  Some({
    sheet,
    undo,
    redo: [(route, with_sheet_base(body, sheet, made))],
    layout,
  })
}

///|
/// 1 歩を変える口。口ごとの URL、断られたときの文、返事の読み方をここに寄せる。
priv enum Api {
  /// POST /api/set（値と式の書き込み）
  SetApi
  /// POST /api/format（書式）
  FormatApi
  /// POST /api/move（範囲の移動）
  MoveApi
  /// POST /api/move で、移動を元に戻すかやり直す（口は同じで、断られたときの文が違う）
  MoveBackApi
  /// POST /api/autofilter（▼ のメニューの条件と、その元に戻す）
  FilterApi
  /// POST /api/sort（並べ替えと、その元に戻す）
  SortApi
  /// POST /api/sheets/move（シートの並べ替えと、その元に戻す）
  SheetMoveApi
  /// POST /api/freeze（見出しのメニューの固定と、その元に戻す）
  FreezeApi
}

///|
fn Api::route(self : Api) -> @view.Route {
  match self {
    SetApi => Set
    FormatApi => Format
    MoveApi | MoveBackApi => Move
    FilterApi => AutoFilter
    SortApi => Sort
    SheetMoveApi => Sheets(MoveSheet)
    FreezeApi => Freeze
  }
}

///|
/// 断られたときに帯に出す文。why はサーバーの error。
fn Api::fail_text(self : Api, status : Int32, why : String) -> String {
  match self {
    SetApi =>
      "書けなかった（\{status}）: " +
      why +
      "。F2 で打った文字から直して、Enter で打ち直す"
    FormatApi => "書式を変えられなかった（\{status}）: " + why
    MoveApi =>
      "動かせなかった（\{status}）: " +
      why +
      "。もう一度切り取ってから貼る"
    // 409 は、移動の後に戻す先が変わったときのほか、戻す間に結合されたなどで動かせないときにも返る。理由は why に任せる
    MoveBackApi => "移動を戻せなかった（\{status}）: " + why
    FilterApi =>
      "フィルターを変えられなかった（\{status}）: " +
      why +
      (if status == 409 { "。▼ から開き直す" } else { "" })
    SortApi => "並べ替えられなかった（\{status}）: " + why
    SheetMoveApi => "シートを移せなかった（\{status}）: " + why
    // 409 は送るまでにほかで固定が変わったとき。断った後に send_freeze がシートの形を読み直すので、今の固定が見えている
    FreezeApi =>
      if status == 409 {
        "ほかで固定が変わったので、固定を変えなかった。今の固定を表示している"
      } else {
        "固定を変えられなかった（\{status}）: " + why
      }
  }
}

///|
/// この 1 歩を戻すときに送る口。
fn Step::api(self : Step) -> Api {
  match self {
    Write(_) => SetApi
    Format(..) => FormatApi
    Move(_) => MoveBackApi
    Filter(..) => FilterApi
    Sort(_) => SortApi
    SheetMove(..) => SheetMoveApi
    Freeze(_) => FreezeApi
    // 行と列の歩は口を本文ごとに持ち、send_lines が送る（ここの口は使わない）
    Lines(_) => SetApi
  }
}

///|
/// 返事から 1 歩を作る。api は送った口。1 つも変えていなければ None。
fn step_of_reply(api : Api, reply : Json) -> Step? {
  if api is FormatApi {
    return format_step_of_reply(reply)
  }
  if api is SortApi {
    // 位置の変わる行が無ければ undo は null で、戻す歩を積まない。読めない返事は skipped_text が帯に出す
    return @view.SortReply::of_json(reply)
      .to_option()
      .bind(r => r.undo)
      .map(b => Sort(b))
  }
  if api is SheetMoveApi {
    // 同じ位置への移動は版を上げず、返事の from_index と to_index が同じ。戻す歩を積まない。
    // 3D 参照の端を書き換えた並べ替えも、逆の並べ替えで元に戻らない（undoable が偽）ので積まない（skipped_text が知らせる）
    return @view.SheetReply::of_json(reply)
      .to_option()
      .bind(r => {
        match r.edit {
          Move(name~, from~, to~) if from != to && r.undoable =>
            Some(SheetMove(sheet=name, from~, to~))
          _ => None
        }
      })
  }
  if api is FreezeApi {
    // 同じ固定の送り直しは版を上げず、戻す歩を積まない。読めない返事は skipped_text が帯に出す
    guard @view.FreezeReply::of_json(reply) is Ok(r) && r.freeze != r.before else {
      return None
    }
    return Some(Freeze(r.undo_body()))
  }
  if api is FilterApi {
    // 条件も隠れも変わらない送り直しは、戻す歩を積まない。読めない返事は skipped_text が帯に出す
    guard @view.FilterReply::of_json(reply) is Ok(r) && !r.unchanged() else {
      return None
    }
    return Some(Filter(sheet=r.sheet, body=r.undo_body()))
  }
  if api is (MoveApi | MoveBackApi) {
    // 元と同じ所への移動は何も変えず、undo は null。読めない返事は skipped_text が帯に出す
    return @view.MoveReply::of_json(reply)
      .to_option()
      .bind(r => r.undo)
      .map(b => Move(b))
  }
  write_step_of_reply(reply).map(w => Write(w))
}

///|
/// 値の書き込みの歩 write に、行を伸ばした返事（本文 body の返事 reply）の伸ばした行を付ける。
/// 伸ばさなかった（手で決めた高さの行で skipped、変わらない）ときと、値の書き込みでない歩は write のまま。
fn with_fit(write : Step, body : @view.SizeBody, reply : Json) -> Step {
  match (write, row_fits_of_reply(body, reply)) {
    (Write(w), fit) if !fit.is_empty() => Write({ ..w, fit, })
    _ => write
  }
}

///|
/// POST /api/format の返事の formatted から作る。1 つも替えていないか、読めない返事は None（読めない返事は skipped_text が
/// 帯に出す）。
fn format_step_of_reply(reply : Json) -> Step? {
  guard @view.FormatReply::of_json(reply) is Ok(r) && !r.formatted.is_empty() else {
    return None
  }
  Some(Format(sheet=r.sheet, restyled=r.formatted))
}

///|
/// step を前に戻す要求の本文。書き込みは @view.revert_body、書式は restore。ほかで変わったセルはサーバーが戻さずに skipped で返す。
/// 元に戻した返事の step を渡すと、やり直しになる。
fn revert_request(step : Step) -> Json {
  match step {
    Write(w) =>
      @view.revert_body(w.sheet, w.written, version=Some(w.version)).to_json()
    Format(sheet~, restyled~) =>
      @view.FormatBody::Restore(
        sheet~,
        items=restyled.map(r => { at: r.at, style: r.before, expect: r.after, }),
        base=None,
      ).to_json()
    // base は移動の後の版のまま送る（並びが違えばサーバーが断る）
    Move(body) => body.to_json()
    Filter(body~, ..) => body
    // base は並べた後の版のまま送る（その後の番地のずれる編集をサーバーが断る）
    Sort(body) => body.to_json()
    // 元の位置へ戻す。base は付けない（並べ替えは番地を変えないので、その後のセルの編集とは食い違わない）
    SheetMove(sheet~, from~, ..) =>
      @view.SheetBody::Move(sheet~, to=from, base=None).to_json()
    Lines(_) => Json::null()
    Freeze(body) => body.to_json()
  }
}

///|
/// 移動の 1 歩が sheet に触れるか（元か先のシートか、restore で書くシート）。
fn @view.MoveBody::touches(self : @view.MoveBody, sheet : String) -> Bool {
  self.mv.from_sheet == sheet ||
  self.mv.to_sheet == sheet ||
  self.restore.iter().any(p => p.0 == sheet)
}

///|
/// 元に戻すとやり直すの列。
priv struct History {
  undo : Array[Step]
  redo : Array[Step]
}

///|
/// 新しく書いた。やり直しの列は消す（戻した後に書くと、古い後の中身へ飛ぶやり直しは意味を持たない）。
fn History::wrote(self : History, step : Step) -> Unit {
  self.undo.push(step)
  self.redo.clear()
}

///|
/// 元に戻すの列の歩 old（同じ値）を new に替える。無ければ（その間に捨てた）何もしない。
fn History::replace(self : History, old : Step, new : Step) -> Unit {
  for i, s in self.undo {
    if physical_equal(s, old) {
      self.undo[i] = new
      return
    }
  }
}

///|
/// 帯の「元に戻す」と「やり直す」を押せるか。列に歩があるか（押しても、並びが古くなった歩は pop_sendable が捨てる）。
fn history_buttons(h : History) -> (Bool, Bool) {
  (!h.undo.is_empty(), !h.redo.is_empty())
}

///|
/// 元に戻した返事の step を、やり直しの列に積む。
fn History::undone(self : History, step : Step) -> Unit {
  self.redo.push(step)
}

///|
/// やり直した返事の step を、元に戻すの列に積む（やり直しの列は残す）。
fn History::redone(self : History, step : Step) -> Unit {
  self.undo.push(step)
}

///|
/// 口 api の返事の skipped（書かなかったセル）を、理由ごとにまとめた帯の文。書かなかったセルが無ければ None。
/// 読めなければ、読めなかったことを言う（書けたように見せない）。1 件でも読めなければ全体を読めなかったとする。
/// 画面と xcel-serve は同じ版でビルドする前提で、サーバーが理由を足したら画面の型も同じ変更で足す。
fn skipped_text(api : Api, reply : Json) -> String? {
  match api {
    // 返事のどこかを読めなければ、元に戻す歩も積まない（write_step_of_reply）ので、読めなかったと言う
    SetApi =>
      match @view.SetReply::of_json(reply) {
        Ok(r) => cell_skips_text(r.skipped)
        Err(m) => Some(unread_reply_text(m))
      }
    FormatApi =>
      match @view.FormatReply::of_json(reply) {
        Ok({ skipped: [], .. }) => None
        Ok({ skipped: list, .. }) =>
          Some(
            "ほかで書式が変わったので、変えなかったセル: " +
            cells_listed(list.map(k => k.at.to_a1())),
          )
        Err(m) => Some(unread_reply_text(m))
      }
    // 移動と並べ替えは、本文の restore で書き戻さなかったものを restored に持つ
    MoveApi | MoveBackApi =>
      match @view.MoveReply::of_json(reply) {
        Ok(r) => restored_text(r.restored)
        Err(m) => Some(unread_reply_text(m))
      }
    SortApi =>
      match @view.SortReply::of_json(reply) {
        Ok(r) => restored_text(r.restored)
        Err(m) => Some(unread_reply_text(m))
      }
    // シートの並べ替えの返事は、書かなかったセルを持たない。式の綴りを書き換えた並べ替えは元に戻せないと知らせる
    SheetMoveApi =>
      match @view.SheetReply::of_json(reply) {
        Ok({ edit: Move(from~, to~, ..), undoable: false, .. }) if from != to =>
          Some(
            "3D 参照の端のシートを入れ替えて式を書き換えたので、このシートの並べ替えは元に戻せない",
          )
        Ok(_) => None
        Err(m) => Some(unread_reply_text(m))
      }
    // フィルターの返事は、書かなかったセルを持たない
    FilterApi =>
      match @view.FilterReply::of_json(reply) {
        Ok(_) => None
        Err(m) => Some(unread_reply_text(m))
      }
    // 固定の返事も、書かなかったセルを持たない
    FreezeApi =>
      match @view.FreezeReply::of_json(reply) {
        Ok(_) => None
        Err(m) => Some(unread_reply_text(m))
      }
  }
}

///|
/// 書き込みの返事を読めなかったときの帯の文。歩も積まない（step_of_reply が None を返す）。lost は積めなかった歩で、
/// 書き込みの返事なら「この操作は元に戻せない」、元に戻すかやり直しの返事なら、反対の列の歩。
fn unread_reply_text(
  m : String,
  lost~ : String = "この操作は元に戻せない",
) -> String {
  "書き込みの返事を読めなかった（\{m}）ので、\{lost}。xcel-serve と画面を同じ版でビルドし直す"
}

///|
/// 移動と並べ替えの restored で、書き戻さなかったものの帯の文。無ければ None。
/// セルは書かなかった理由ごとに、丸ごと書けなかったシートは理由を添え、部品と式は数だけを言う。
fn restored_text(r : @view.Restored) -> String? {
  // 移動は元と先の 2 つのシートに書き戻すので、セルはシートごとに分けてシートの名前を付ける
  let names : Array[String] = []
  for k in r.skipped {
    if k is Cell(sheet~, ..) && !names.contains(sheet) {
      names.push(sheet)
    }
  }
  let cells = names.filter_map(name => {
    cell_skips_text(
      r.skipped.filter_map(k => {
        if k is Cell(sheet~, skip~) && sheet == name {
          Some(skip)
        } else {
          None
        }
      }),
    ).map(t => name + ": " + t)
  })
  let sheets = r.skipped.filter_map(k => {
    match k {
      Sheet(sheet~, message~) => Some(sheet + "（" + message + "）")
      _ => None
    }
  })
  let parts = r.skipped.filter(k => k is (Part(..) | Formula(..))).length()
  join_notes([
    join_notes(cells.map(t => Some(t))),
    if sheets.is_empty() {
      None
    } else {
      Some("書き戻せなかったシート: " + sheets.join("、"))
    },
    if parts == 0 {
      None
    } else {
      Some(
        "その後にほかで変わった \{parts} か所（結合、規則、名前、式など）は書き戻さなかった",
      )
    },
  ])
}

///|
/// 値の書き込みで書かなかったセルを、理由ごとにまとめた帯の文。出す順は、ほかで変わった、結合、配列数式、書けなかった。
fn cell_skips_text(list : Array[@view.CellSkip]) -> String? {
  let changed = list.filter_map(k => {
    match k.why {
      // ほかで変わったセルは、今の中身も言う（何に変わったので戻さなかったかが分かる）
      Changed | StyleChanged(..) =>
        Some(k.at.to_a1() + "（今は " + entry_shown(k.now) + "）")
      _ => None
    }
  })
  let merged = list.filter_map(k => {
    if k.why is Merged(..) {
      Some(k.at.to_a1())
    } else {
      None
    }
  })
  let array = list.filter_map(k => {
    if k.why is InArray(..) {
      Some(k.at.to_a1())
    } else {
      None
    }
  })
  // モデルが断ったセルは、サーバーの message を添えて出す
  let rejected = list.filter_map(k => {
    match k.why {
      Rejected(message~) => Some(k.at.to_a1() + "（" + message + "）")
      _ => None
    }
  })
  let part = (head : String, ats : Array[String], listed : Bool) => {
    if ats.is_empty() {
      None
    } else if listed {
      Some(head + cells_listed(ats))
    } else {
      Some(head + ats.join("、"))
    }
  }
  join_notes([
    part(
      "ほかで変わったので、変えなかったセル: ", changed, true,
    ),
    part(
      "結合したセルの中なので、書かなかったセル: ", merged, true,
    ),
    part(
      "配列数式の範囲なので、書かなかったセル: ", array, true,
    ),
    part("書けなかったセル: ", rejected, false),
  ])
}

///|
/// 断りの文に並べるセルの数。超えた分は「ほか N セル」にする（数千のセルの貼り付けで帯を埋めない）
const SKIPPED_SHOWN : Int32 = 3

///|
/// セルの並びを、先頭の SKIPPED_SHOWN 件と残りの件数の文にする。
fn cells_listed(ats : Array[String]) -> String {
  if ats.length() <= SKIPPED_SHOWN {
    return ats.join("、")
  }
  ats[:SKIPPED_SHOWN].join("、") +
  " ほか \{ats.length() - SKIPPED_SHOWN} セル"
}

///|
/// シート sheet の行か列の編集に合わせて、履歴をずらす。サーバーが編集でしたのと同じことを、戻す中身にもする。
/// - 書いた式の参照は、どのシートの 1 歩でも @formula.line_edit_rewrite で書き換える（ほかのシートの式も、編集したシートを指していればずれる）
/// - 編集したシートの 1 歩は、書いたセル（書式の 1 歩なら書式を変えたセル）の番地をずらす。消えた行か列のセルを含む 1 歩は、戻す先が無いので捨てる
///   （1 歩の一部だけを戻すと、まとめて書いたものが半端に戻る）
/// 返すのは、元に戻すとやり直すの列から捨てた歩の数（どちらも人が戻せなくなった操作なので足す）。
fn History::shift_lines(
  self : History,
  sheet : String,
  edit : @core.LineEdit,
) -> Int32 {
  let rewrite = @formula.line_edit_rewrite(sheet, edit)
  let entry = fn(home : String, e : @view.Entry) -> @view.Entry {
    match e {
      Formula(text) =>
        // 読めない式はサーバーも書き換えないので、そのまま残す
        match rewrite(text, home, 0, 0) {
          Some(t) => Formula(t)
          None => e
        }
      Value(_) => e
    }
  }
  // 編集したシートのセルの番地をずらす。消えた行か列なら None
  let shifted = fn(home : String, at : @core.CellRef) -> @core.CellRef? {
    if home == sheet {
      edit.cell(at)
    } else {
      Some(at)
    }
  }
  let shift = fn(list : Array[Step]) -> Array[Step] {
    let out = []
    for step in list {
      match step {
        // 値と高さの歩の高さ（fit）の行も、書いたセルと同じくずらす。行が消えたら歩ごと捨てる
        Write({ sheet: home, written, fit, .. } as ws) => {
          let fit = if home == sheet {
            shift_fits(fit, edit)
          } else {
            Some(fit)
          }
          let moved = []
          for w in written {
            guard shifted(home, w.at) is Some(at) else { break }
            moved.push({
              ..w,
              at,
              before: entry(home, w.before),
              after: entry(home, w.after),
            })
          }
          if moved.length() == written.length() && fit is Some(fit) {
            out.push(Write({ ..ws, written: moved, fit, }))
          }
        }
        Format(sheet=home, restyled~) => {
          let moved = []
          for r in restyled {
            guard shifted(home, r.at) is Some(at) else { break }
            moved.push({ ..r, at, })
          }
          if moved.length() == restyled.length() {
            out.push(Format(sheet=home, restyled=moved))
          }
        }
        // 版（base）を持つ移動と並べ替えの歩は、送るときに pop_sendable が並びで送れるかを決めるので、残す。
        // 版を持たない移動の歩（画面が作る revert_request）は、編集したシートに触れていれば捨てる（範囲と restore と
        // expect をずらし直す手間に見合わない）
        Move(body) =>
          if body.base is Some(_) || !body.touches(sheet) {
            out.push(step)
          }
        Filter(sheet=home, ..) => if home != sheet { out.push(step) }
        Freeze(body) => if body.sheet != sheet { out.push(step) }
        Sort(body) =>
          if body.base is Some(_) || body.sheet != sheet {
            out.push(step)
          }
        // 行と列の歩も、送るときに pop_sendable が並びで決める
        Lines(_) => out.push(step)
        // 行の編集はシートの並びを変えない
        SheetMove(..) => out.push(step)
      }
    }
    out
  }
  let undo = shift(self.undo)
  let redo = shift(self.redo)
  let dropped = self.undo.length() -
    undo.length() +
    self.redo.length() -
    redo.length()
  self.undo.clear()
  self.undo.append(undo)
  self.redo.clear()
  self.redo.append(redo)
  dropped
}

///|
/// 行と列、移動、並べ替えの歩の、本文の番地の並びの版。サーバーは本文の base の並びが今と同じかを見て（Edits::admit）、
/// 違えば 409 で断る。版を持たない歩は None。
fn Step::rows_base(self : Step) -> Int32? {
  match self {
    Lines(l) => Some(l.layout)
    Sort(b) => b.base
    // 画面が作る移動の本文（revert_request）は base を持たない。shift_lines が編集したシートで捨てる
    Move(b) => b.base
    Write(_) | Format(..) | Filter(..) | SheetMove(..) | Freeze(_) => None
  }
}

///|
/// 元に戻す（undo）かやり直す（redo）の列の先頭から、今の番地の並びで送れる歩を取り出す。
/// 並びの版（rows_base）を持つ歩は、それが今の並び（layout）と同じなら送れる（@view.RowsLayout::fits）。送れない歩は捨て、その数も返す。
/// WHY event で捨てない: 自分の編集の event では、下に積んだ歩の並びの版は same_rows に無い。上の歩を元に戻すと
/// 番地が戻り（same_rows に戻り）、送れるようになる。ほかの画面の編集も、そこで元に戻されれば送れるようになる
fn History::pop_sendable(
  self : History,
  r : Revert,
  layout : @view.RowsLayout,
) -> (Step?, Int32) {
  let list = match r {
    Undo => self.undo
    Redo => self.redo
  }
  let mut dropped = 0
  while list.pop() is Some(step) {
    match step.rows_base() {
      Some(b) if !layout.fits(b) => dropped += 1
      _ => return (Some(step), dropped)
    }
  }
  (None, dropped)
}

///|
/// 行、列、範囲、シートが動いて、元に戻すの歩を捨てたときに帯に出す文。捨てていなければ None。
fn dropped_steps_text(dropped : Int32) -> String? {
  if dropped <= 0 {
    None
  } else {
    Some(
      "ほかで行、列、範囲かシートが動いたので、その前に行った \{dropped} 件の操作を元に戻せなくなった",
    )
  }
}

///|
/// シートの足し、名前の変更、削除、並べ替えに合わせて、履歴を直す。サーバーが編集でしたのと同じことを、戻す中身にもする。
/// - 書いた式の参照は、どのシートの 1 歩でも @formula.sheet_edit_rewrite で書き換える（名前を変えたシートを指せば新しい名前、消したシートなら #REF!、
///   並べ替えで 3D 参照の端が入れ替われば隣のシート）
/// - 名前を変えたシートの 1 歩は、新しい名前のシートの 1 歩にする。消したシートの 1 歩は、戻す先が無いので捨てる
/// - 並べ替えの 1 歩は、戻す位置をほかの削除と並べ替えに合わせてずらす
/// sheets は編集の前の全部のシートの並び（隠したシートも数える。3D 参照の端と、並べ替えの位置はこの並びの番号）。
/// 返すのは、元に戻すとやり直すの列から捨てた歩の数。
fn History::apply_sheet_edit(
  self : History,
  edit : @core.SheetEdit,
  sheets~ : Array[String],
) -> Int32 {
  let rewrite = @formula.sheet_edit_rewrite(edit, sheets~)
  let entry = fn(home : String, e : @view.Entry) -> @view.Entry {
    match e {
      Formula(text) =>
        // 読めない式はサーバーも書き換えないので、そのまま残す
        match rewrite(text, home, 0, 0) {
          Some(t) => Formula(t)
          None => e
        }
      Value(_) => e
    }
  }
  // 編集の前の並びの位置 k の、編集の後の位置（並べ替えの歩が戻す位置）。足すのは末尾なので前の位置は動かない
  let position_after = fn(k : Int32) -> Int32 {
    match edit {
      Move(from=f, to=t, ..) => @core.sheet_index_after_move(k, f, t)
      Delete(name~) =>
        match @core.find_name(sheets, name) {
          Some(d) if k > d => k - 1
          // 末尾を消したら、末尾の位置へ戻す
          _ => @cmp.minimum(k, sheets.length() - 2)
        }
      Add(..) | Rename(..) => k
    }
  }
  // 編集の後のシートの名前。消したシートなら None
  let home_after = fn(home : String) -> String? {
    match @core.sheet_after(home, edit) {
      Named(name) => Some(name)
      Gone => None
    }
  }
  let fix = fn(list : Array[Step]) -> Array[Step] {
    list.filter_map(step => {
      match step {
        Write({ sheet: home, written, .. } as ws) =>
          home_after(home).map(sheet => {
            Write({
              ..ws,
              sheet,
              written: written.map(w => {
                ..w,
                before: entry(home, w.before),
                after: entry(home, w.after),
              }),
            })
          })
        Format(sheet=home, restyled~) =>
          home_after(home).map(sheet => Format(sheet~, restyled~))
        // 移動の歩は、名前を変えたか消したシートに触れていれば捨てる（shift_lines と同じ）
        Move(body) =>
          match edit {
            Add(..) | Move(..) => Some(step)
            Rename(from=name, ..) | Delete(name~) =>
              if body.touches(name) {
                None
              } else {
                Some(step)
              }
          }
        Sort(body) =>
          home_after(body.sheet).map(sheet => Sort({ ..body, sheet, }))
        // 行と列の歩は、シートの編集で並びが変わり送れなくなる（シートの編集は逆を持たない）。削除の控えは
        // シートの名前でも照らすので名前を直して残せない。並べ替えは番地も名前も変えないので残す
        Lines(_) => if edit is Move(..) { Some(step) } else { None }
        SheetMove(sheet=home, from~, to~) =>
          home_after(home).map(sheet => {
            // 歩が編集の前の並びを表す（sheets の to の位置にこのシートがある）ときだけ、位置を付け替える。自分の並べ替えの
            // event が、その歩を積んだ後に届いたときは、sheets はその並べ替えの前の並びなので付け替えない
            guard sheets.get(to) is Some(n) && @core.same_name(n, home) else {
              return SheetMove(sheet~, from~, to~)
            }
            SheetMove(sheet~, from=position_after(from), to=position_after(to))
          })
        Freeze(body) =>
          home_after(body.sheet).map(sheet => Freeze({ ..body, sheet, }))
        Filter(sheet=home, body~) =>
          home_after(home).map(sheet => {
            guard body is Object(o) else { return Filter(sheet~, body~) }
            let o = o.copy()
            o["sheet"] = Json::string(sheet)
            Filter(sheet~, body=Json::object(o))
          })
      }
    })
  }
  let undo = fix(self.undo)
  let redo = fix(self.redo)
  let dropped = self.undo.length() -
    undo.length() +
    self.redo.length() -
    redo.length()
  self.undo.clear()
  self.undo.append(undo)
  self.redo.clear()
  self.redo.append(redo)
  dropped
}

///|
/// 行と列の削除の返事が戻せない削除（undo が null）なら、帯に出す文。理由はサーバーの返事の undo_blocked。
/// 戻せる削除と、削除でない返事は None。
fn delete_blocked(reply : LineReply) -> String? {
  guard reply is Edited({ edit: Delete(..), undo: None, undo_blocked, .. }) else {
    return None
  }
  Some(
    "この削除は元に戻せない" +
    undo_blocked.map(w => "（\{w}）").unwrap_or(""),
  )
}

///|
/// 行と列の 1 歩を送った（undo なら元に戻した、でなければやり直した）後の歩。v は最後の返事の版、last は最後の返事。
/// 挿入と削除は、最後の返事の undo を逆向きの本文にする（削除の undo はサーバーの控えを指す deleted を持ち、
/// 前の本文の base を替えただけでは送れないため）。ほかは本文の base を v に替える。
/// やり直した削除が戻せない（delete_blocked）なら None で、歩を積まない。
fn next_line_step(
  l : LineStep,
  undo : Bool,
  v : Int32,
  last : LineReply,
) -> LineStep? {
  if delete_blocked(last) is Some(_) {
    return None
  }
  let re = (xs : Array[(@view.Route, Json)]) => {
    xs.map(p => (p.0, with_sheet_base(p.1, l.sheet, v)))
  }
  // 挿入と削除は、最後の返事の undo を逆向きの本文にする
  let back = if last is Edited(_) { Some(last.undo()) } else { None }
  if back is Some([]) {
    return None
  }
  let (u, r) = if undo {
    (re(l.undo), back.unwrap_or(re(l.redo)))
  } else {
    (back.unwrap_or(re(l.undo)), re(l.redo))
  }
  // 挿入と削除の本文は、戻した返事の版の並びで作り直す。隠すと大きさは並びを変えないので、元の並びのまま
  let layout = if back is Some(_) { v } else { l.layout }
  Some({ ..l, undo: u, redo: r, layout, })
}

///|
/// 削除を元に戻した返事の restored.skipped（削除の後にほかで変わったので書き戻さなかった部分）を伝える文。無ければ None。
fn restore_skipped_text(reply : LineReply) -> String? {
  guard reply is Edited({ restored: Some({ skipped, .. }), .. }) &&
    !skipped.is_empty() else {
    return None
  }
  Some(
    "削除を元に戻したが、削除の後にほかで変わった \{skipped.length()} か所（結合、規則、名前、式など）は書き戻さなかった",
  )
}

///|
/// 番地のずれる event（rows、move、sort、sheets）が届いた後の、今の並びの版。届いた並びは layout。前の event より古い event は
/// 覚えない（SSE と返事の届く順が入れ替わる画面だけの決まり）。
fn layout_after_event(
  now : @view.RowsLayout,
  layout : @view.RowsLayout,
) -> @view.RowsLayout {
  if layout.version < now.version {
    now
  } else {
    layout
  }
}

///|
/// 行と列の歩を元に戻すかやり直した返事 last の後の、帯の知らせ。dropped は送る前に捨てた歩の知らせ。捨てた歩の知らせを先に、
/// やり直した削除が今度は戻せないこと（このとき next_line_step も None を返す）か書き戻さなかったセルを後につなぐ。
/// 戻せない削除（削除の返事）と書き戻さなかったセル（削除を戻した返事）は、1 つの返事で両方は立たない。
fn line_reply_note(
  dropped : String?,
  last : Result[LineReply, String],
) -> String? {
  match last {
    Ok(r) => join_notes([dropped, delete_blocked(r), restore_skipped_text(r)])
    Err(m) =>
      join_notes([
        dropped,
        Some(
          unread_reply_text(
            m,
            lost="続けて元に戻すかやり直すことはできない",
          ),
        ),
      ])
  }
}
