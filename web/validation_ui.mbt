///|
/// 入力規則。選んだセルの選択肢を ▼ から選ぶ、打った値が規則に合わなければ error_style に従って断るか知らせる。
/// 規則と選択肢はサーバーが持つ（/api/cell の validation、/api/validate）。Excel と同じく、規則を見るのは人がセルに
/// 打ったときだけで、貼り付けとフィルは見ない。DOM は dom_validation.mbt。

///|
/// 選択肢の 1 つ。text は一覧に出す文字、entry は選んだときに書く中身。
#warnings("-unused_value")
#derive(Debug)
priv struct Choice {
  text : String
  entry : @view.Input
}

///|
/// 選んだセルの入力規則のうち、画面が使う所（/api/cell の validation、@view.validation_json の形）。
priv struct CellRule {
  /// ▼ に出す選択肢。選択肢の規則で、ドロップダウンを出す設定で、選択肢を展開できたときだけ Some
  choices : Array[Choice]?
}

///|
/// /api/cell の validation を読む。規則が無ければ None。
/// "A,B" と並べた選択肢は、Excel と同じく打ったのと同じに読む（"1" は数の 1 になる）。範囲の選択肢はセルの値をそのまま書く。
/// FIXME: 範囲の選択肢の数は標準の形で出す（Excel は元のセルの表示の形で出す。日付がシリアル値に見える）
fn CellRule::of_json(
  j : Json?,
  date_system : @core.DateSystem,
  today~ : Int32?,
) -> CellRule? {
  guard j is Some(Object(_) as v) else { return None }
  let dropdown = field(v, "show_dropdown") is Some(True)
  let choices = match (str(field(v, "type")), field(v, "choices")) {
    (Some("list"), Some(Array(items))) if dropdown => {
      let literal = str(field(v, "source")).bind(@core.parse_list_literal)
        is Some(_)
      Some(items.map(x => choice_of(x, literal, date_system, today)))
    }
    _ => None
  }
  Some({ choices, })
}

///|
fn choice_of(
  x : Json,
  literal : Bool,
  date_system : @core.DateSystem,
  today : Int32?,
) -> Choice {
  match x {
    String(s) if literal =>
      { text: s, entry: @view.parse_input(s, date_system~, today~), }
    String(s) => { text: s, entry: { entry: Value(Text(s)), num_fmt: None, }, }
    Number(n, ..) =>
      {
        text: @core.general_number(n),
        entry: { entry: Value(Number(n)), num_fmt: None, },
      }
    True =>
      { text: "TRUE", entry: { entry: Value(Bool(true)), num_fmt: None, }, }
    False =>
      { text: "FALSE", entry: { entry: Value(Bool(false)), num_fmt: None, }, }
    _ => { text: "", entry: { entry: Value(Empty), num_fmt: None, }, }
  }
}

///|
/// 規則に合わない値を打ったときに出す dialog の中身と、押せる答え。
priv struct Refusal {
  title : String
  text : String
  /// 押せる答え（出す文字, 答え）。左から並べ、先頭に focus を置く
  buttons : Array[(String, RefusalAnswer)]
}

///|
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum RefusalAnswer {
  /// 打った値を書く
  KeepInput
  /// 書かずに、打った文字のままセルの編集に戻る
  Retry
  /// 書かずに、打つ前の中身に戻す
  Discard
}

///|
/// /api/validate が ok: false と一緒に返した規則（@view.validation_json の形）から、dialog を作る。
/// ボタンと答えは Excel に合わせる。停止は再試行とキャンセル、注意は続けるか（はい、いいえ、キャンセル）、
/// 情報は OK とキャンセル。Esc はどれもキャンセル（Discard）。
/// 規則にメッセージが無いときの文は Excel の既定の文に似せ、題は「入力規則」にする。
fn Refusal::of_rule(rule : Json) -> Refusal {
  let msg = field(rule, "error")
  let title = str(msg.bind(m => field(m, "title")))
    .filter(t => t != "")
    .unwrap_or("入力規則")
  // 既定の文は、次に何をすればよいかまで書く（選択肢の規則なら ▼ から選べる）
  let text = str(msg.bind(m => field(m, "text")))
    .filter(t => t != "")
    .unwrap_or(
      if str(field(rule, "type")) is Some("list") {
        "このセルの選択肢に無い値。▼ の一覧から選ぶか、選択肢の値を打ち直す。"
      } else {
        "このセルの入力規則に合わない値。規則に合う値を打ち直す。"
      },
    )
  match str(field(rule, "error_style")) {
    Some("warning") =>
      {
        title,
        text: text + "\n続けますか？",
        buttons: [
          ("はい", KeepInput),
          ("いいえ", Retry),
          ("キャンセル", Discard),
        ],
      }
    Some("information") =>
      {
        title,
        text,
        buttons: [("OK", KeepInput), ("キャンセル", Discard)],
      }
    _ =>
      {
        title,
        text,
        buttons: [("再試行", Retry), ("キャンセル", Discard)],
      }
  }
}

///|
/// どのセルに何を打ったか（断りの dialog と、再試行で戻れないときの知らせの頭に置く）。
priv struct Typed {
  sheet : String
  at : @core.CellRef
  text : String
}

///|
/// 開いているシート open から見た、打ったセル。開いているシートのセルなら番地だけ、別のシートならシートの名前も付ける。
fn Typed::cell(self : Typed, open : String?) -> String {
  if open == Some(self.sheet) {
    self.at.to_a1()
  } else {
    "シート \{self.sheet} の \{self.at.to_a1()}"
  }
}

///|
/// 開いているシート open から見た、打ったセルと文字。
fn Typed::label(self : Typed, open : String?) -> String {
  "\{self.cell(open)} に打った「\{self.text}」"
}

///|
/// 断りの文の頭に、どのセルに何を打った断りかを足す（open は開く時点のシート）。確かめの返事は確定した後に届き、選択は
/// 次のセルへ移っているか、続けて届いた断りの前の答えで別のセルにあるので、「このセル」だけではどの断りか分からない。
fn Refusal::about(self : Refusal, typed : Typed, open : String?) -> Refusal {
  { ..self, text: typed.label(open) + "\n" + self.text, }
}

///|
/// 打った文字 text をセル at に書く前に、入力規則に合うかをサーバーに確かめる。合えば書く。
/// 合わなければ dialog で聞き、答えに従って書く、編集に戻る、やめる。確かめられなければ書いて、帯に理由を出す。
/// n は確定の番号（Checks::committed）。返事か答えの前に同じセルへ書き直していたら、何もしない（新しい値を古い値で上書きしない）。
fn check_then_write(
  app : App,
  sheet : String,
  at : @core.CellRef,
  n : Int32,
  text : String,
  input : @view.Input,
  clash? : ClashCommit,
) -> Unit {
  let query = [("name", sheet), ("at", at.to_a1()), ("input", text)]
  fetch_text(@view.Route::Validate, query, app.token, fn(status, body) {
    guard app.checks.is_last(sheet, at, n) else { return }
    match Checked::of_reply(status, body) {
      Accepted => write_entry(app, sheet, at, input, clash?)
      Refused(r) =>
        ask_refusal(app, r, { sheet, at, text, }, fn(answer) {
          // 前の断りの答えを待つ間に、同じセルへ書き直していた
          guard app.checks.is_last(sheet, at, n) else { return }
          answer_refusal(app, sheet, at, text, input, answer, clash?)
        })
      // 書けた後の帯に理由を残す（send_step は書けたときに帯を note で書き直す）
      Unchecked(note) => write_entry(app, sheet, at, input, note~, clash?)
    }
  })
}

///|
/// /api/validate の返事の読み分け。
priv enum Checked {
  /// 合う。書く
  Accepted
  /// 合わない。dialog で聞く
  Refused(Refusal)
  /// 確かめられなかった。書いて、帯にこの文を出す（人の打った値を、xcel の評価の不足で止めないため）
  Unchecked(String)
}

///|
fn Checked::of_reply(status : Int32, body : String) -> Checked {
  let j = @json.parse(body) catch { _ => Json::null() }
  match (status, field(j, "ok")) {
    (200, Some(True)) => Accepted
    (200, Some(False)) =>
      Refused(Refusal::of_rule(field(j, "rule").unwrap_or(Json::null())))
    _ =>
      Unchecked(
        "入力規則を確かめられなかった: " +
        @view.error_of_reply(j).unwrap_or("（\{status}）"),
      )
  }
}

///|
fn answer_refusal(
  app : App,
  sheet : String,
  at : @core.CellRef,
  text : String,
  input : @view.Input,
  answer : RefusalAnswer,
  clash? : ClashCommit,
) -> Unit {
  match answer {
    KeepInput => write_entry(app, sheet, at, input, clash?)
    // Excel と同じく、打った文字のまま編集に戻る。打っている間の衝突も戻す（次の確定も上書きせずに確かめる）
    Retry =>
      if resume_edit(app, sheet, at, text, clash=clash.map(c => c.clash)) {
        if clash is Some(c) {
          show_clash(Some(c.clash))
        }
      } else {
        // 返事を待つ間にほかのセルで打ち始めていたか、別のシートへ移った。打った文字は書いていない
        app.notify(n => {
          n.refused(
            unreturned_text({ sheet, at, text, }, app.sheet.map(sv => sv.name)),
          )
        })
      }
    Discard =>
      // 確定で動いた選択を、打ったセルへ戻す。別のシートへ移っていたか、ほかのセルで打っていたら戻さない
      // （打っている間に選択を動かすと、打っていた文字が戻した先のセルに書かれる）
      if app.sheet is Some(sv) && sv.name == sheet && !app.edit.is_typing() {
        select_cell(app, at)
      }
  }
}

///|
/// 確定で動いた選択を、打ったセル (sheet, at) へ戻し、打った文字 text のまま編集に戻る。打っている間の衝突 clash も戻す。
/// 別のシートへ移っていたか、ほかのセルで打ち始めていたら戻さず偽。
fn resume_edit(
  app : App,
  sheet : String,
  at : @core.CellRef,
  text : String,
  clash~ : EditClash? = None,
) -> Bool {
  let same_sheet = app.sheet is Some(sv) && sv.name == sheet
  guard app.edit.reopen(clash~, same_sheet~) is Some(next) else { return false }
  select_cell(app, at)
  app.edit = next
  set_input_text(text)
  select_editor_text()
  schedule(app)
  true
}

///|
/// ▼ を出すか（選んだセルが選択肢の規則で、ドロップダウンを出す設定で、編集していない）。
/// 編集中に選ぶと、続く確定が選んだ値を打っていた文字で上書きするので、編集中は出さない。
fn App::dropdown_choices(self : App) -> Array[Choice]? {
  match self.cell.rule() {
    Some({ choices: Some(cs), }) if !self.is_editing() => Some(cs)
    _ => None
  }
}

///|
/// ▼ の一覧を開く。選んだら書き、選んだセルにとどまる（Excel と同じ）。
fn open_dropdown(app : App) -> Unit {
  guard app.sheet is Some(sv) && app.dropdown_choices() is Some(cs) else {
    return
  }
  let at = app.sel.cursor
  let sheet = sv.name
  let mark = app.mark_open(sv)
  let current = app.cell.input()
  let texts = FixedArray::from_array(cs.map(c => c.text))
  let selected = cs.search_by(c => c.text == current).unwrap_or(-1)
  show_dropdown_list(texts, selected, fn(i) {
    guard cs.get(i) is Some(c) else { return }
    // 選んでいる間に別のセルへ移っていたら書かない
    guard app.sel.cursor == at && app.still_open(mark) is Some(_) else {
      return
    }
    if app.cell.info() is Some(i) {
      i.input = c.text
    }
    set_bar_text(c.text)
    app.checks.committed(sheet, at) |> ignore
    write_entry(app, sheet, at, c.entry)
  })
}

///|
/// 断りの再試行で、打ったセルの編集に戻れなかった（ほかのセルで打っているか、別のシートへ移った）ときの知らせ。
/// 書いていないことと、どこで打ち直せばよいかを言う（open は開いているシート）。
fn unreturned_text(typed : Typed, open : String?) -> String {
  typed.label(open) +
  "は規則に合わないので書いていない。\{typed.cell(open)} を選んで打ち直す"
}
