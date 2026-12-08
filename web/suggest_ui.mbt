///|
/// 式を打っている間の、関数の名前の候補と引数のヒント。候補は打っている語で始まる関数（@view.function_candidates）で、
/// ↑↓ で選び、Tab か押して確定すると、語を名前と `(` に置き換える。Esc で閉じ、次に打つまで出さない。
/// ヒントは caret を囲む関数の呼び出し（@view.call_at）の引数名（@formula.function_args）で、caret の引数を太くする。
/// 関数の名前と引数名は formula の一覧だけから引き、画面には写さない。

///|
/// 出している候補。start は式の中の語の始まり、active は選んでいる候補の番号。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Suggest {
  start : Int32
  names : Array[String]
  active : Int32
}

///|
/// 一度に見せる候補の数。
const SUGGEST_ROWS : Int32 = 8

///|
/// 今の文字と caret から候補を作り直す。前と同じ一覧なら選んでいる番号を残す。
fn refresh_suggest(app : App, text : String, caret : Int32) -> Unit {
  let found = @view.function_candidates(text, caret)
  app.update_typing(t => t.suggested(t.suggest.refresh(found)))
}

///|
/// 出している候補。閉じているか、Esc で閉じた後なら None。
fn SuggestView::shown(self : SuggestView) -> Suggest? {
  match self {
    Shown(s) => Some(s)
    Off | Hidden => None
  }
}

///|
/// 今の文字の候補 found（語の始まり, 名前）から、次に出す候補の面。Esc で閉じた後（Hidden）は、次に打つまで出さない。
/// 前と同じ名前の一覧なら選んでいる番号を残し、違えば先頭を選ぶ。
fn SuggestView::refresh(
  self : SuggestView,
  found : (Int32, Array[String])?,
) -> SuggestView {
  guard !(self is Hidden) && found is Some((start, names)) else {
    return if self is Hidden { Hidden } else { Off }
  }
  let active = match self {
    Shown(s) if s.names == names => s.active
    _ => 0
  }
  Shown({ start, names, active, })
}

///|
/// ↑（d が -1）か ↓（d が 1）で選ぶ候補を動かす。端を越えたら反対の端へ回る。
fn Suggest::step(self : Suggest, d : Int32) -> Suggest {
  let n = self.names.length()
  { ..self, active: (self.active + d + n) % n, }
}

///|
/// 式 text の start から caret の語を、関数の名前 name と `(` に置き換えた式と、置き換えた後の caret。
fn replace_word(
  text : String,
  start : Int32,
  caret : Int32,
  name : String,
) -> (String, Int32) {
  let put = name + "("
  (
    text.clamped_view(end=start).to_owned() +
    put +
    text.clamped_view(start=caret).to_owned(),
    start + put.length(),
  )
}

///|
/// 引数のヒントの (文字, 太くするか) の並び。`NAME(a, b, ...)` で、n 番目の引数を太くする。
/// 繰り返しの `...` を越えた番号は、`...` の前の引数を太くする。`...` が無く、引数の数を越えた番号は太くしない。
fn hint_parts(
  name : String,
  args : Array[String],
  n : Int32,
) -> Array[(String, Bool)] {
  let out = [(name + "(", false)]
  let last = if args.last() is Some("...") {
    args.length() - 2
  } else {
    args.length() - 1
  }
  let bold = if n <= last {
    n
  } else if args.last() is Some("...") {
    last
  } else {
    -1
  }
  for k, a in args {
    if k > 0 {
      out.push((", ", false))
    }
    out.push((a, k == bold))
  }
  out.push((")", false))
  out
}

///|
/// 候補の面に渡す JSON。`{"items": [{"name", "active"}], "first": 見せる最初の番号, "hint": [[文字, 太いか]]}`。
/// 候補もヒントも無ければ null。見せる候補は、選んでいる候補が入るように SUGGEST_ROWS 件ずつ。
fn suggest_json(s : Suggest?, hint : Array[(String, Bool)]) -> Json {
  let hint_json = Json::array(
    hint.map(p => Json::array([Json::string(p.0), Json::boolean(p.1)])),
  )
  match s {
    None if hint.is_empty() => Json::null()
    None => { "items": [], "first": 0, "hint": hint_json }
    Some(s) => {
      let first = @cmp.maximum(0, s.active - SUGGEST_ROWS + 1)
      let shown = s.names[first:@cmp.minimum(
          s.names.length(),
          first + SUGGEST_ROWS,
        )]
      let items = Json::array(
        shown
        .iter()
        .mapi((k, n) => {
          let j : Json = {
            "name": Json::string(n),
            "active": Json::boolean(first + k == s.active),
          }
          j
        })
        .collect(),
      )
      {
        "items": items,
        "first": Json::number(first.to_double()),
        "hint": hint_json,
      }
    }
  }
}

///|
/// 描くたびに、候補とヒントの面を今の文字と caret に合わせる。編集していなければ閉じる。
fn paint_suggest(app : App) -> Unit {
  guard app.typing() is Some(t) else {
    show_suggest("null")
    return
  }
  let text = input_text_now()
  let caret = input_caret()
  refresh_suggest(app, text, caret)
  let hint = match @view.call_at(text, caret) {
    Some((name, n)) =>
      match @formula.function_args(name) {
        Some(args) => hint_parts(name, args, n)
        None => []
      }
    None => []
  }
  show_suggest(suggest_json(t.suggest.shown(), hint).stringify())
}

///|
/// 候補を出している間のキー。↑↓ で選び、Tab で確定し、Esc で閉じる。受けたら true。
fn suggest_key(app : App, key : String) -> Bool {
  // 打った後、まだ描いていなければ一覧が古いので、今の文字で作り直してから受ける
  refresh_suggest(app, input_text_now(), input_caret())
  guard app.typing() is Some({ suggest: Shown(s), .. }) else { return false }
  match key {
    "ArrowDown" => app.update_typing(t => t.suggested(Shown(s.step(1))))
    "ArrowUp" => app.update_typing(t => t.suggested(Shown(s.step(-1))))
    "Tab" => {
      accept_suggest(app, s.active)
      return true
    }
    "Escape" => app.update_typing(t => t.suggested(Hidden))
    _ => return false
  }
  schedule(app)
  true
}

///|
/// k 番目の候補で、打っている語を名前と `(` に置き換える。
fn accept_suggest(app : App, k : Int32) -> Unit {
  guard app.typing() is Some({ suggest: Shown(s), .. }) &&
    s.names.get(k) is Some(name) else {
    return
  }
  let (next, at) = replace_word(input_text_now(), s.start, input_caret(), name)
  put_typed(app, next, at)
  app.update_typing(t => t.accepted())
  schedule(app)
}
