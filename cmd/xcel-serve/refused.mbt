///|
/// 書き込みの口の断り。status は HTTP の状態の番号。返事は `{"error": message}` に extra の欄を足した JSON（Refused::to_json）。
/// extra は断りに添える欄で、結合を塞ぐ断り（refused_of_calc の MergeBlocked）の blocking（塞いでいるセル）と、
/// 削除で消える未解決のコメントの断り（open_comments_refused）の open_comments が使う。
priv struct Refused {
  status : Int32
  message : String
  extra : Map[String, Json]
}

///|
/// 添える欄の無い断り。断りはこれで組む（extra を足す refused_of_calc の MergeBlocked と open_comments_refused だけが字面で組む）。
fn refused(status : Int32, message : String) -> Refused {
  { status, message, extra: {}, }
}

///|
/// 断りの返事の本文。error_json に extra の欄を足す。
fn Refused::to_json(self : Refused) -> Json {
  guard error_json(self.message) is Object(o) else { panic() }
  for k, v in self.extra {
    o[k] = v
  }
  Json::object(o)
}

///|
/// シートが無いときの断りの文。名前で引く口と、Calc の NoSheet を写す所が同じ文を返すよう、ここで決める。
fn no_sheet_message(name : String) -> String {
  "シートが無い: " + name
}

///|
/// シートを名前で引く。無ければ 404 の断り。
fn State::sheet_named(
  self : State,
  name : String,
) -> Result[@core.Sheet, Refused] {
  match self.book.sheet(name) {
    Some(s) => Ok(s)
    None => Err(refused(404, no_sheet_message(name)))
  }
}

///|
/// Calc が断った理由を、エージェントが読む 1 行の文にする。set の skipped の Rejected が使う。
fn calc_refusal_message(e : @calc.CalcError) -> String {
  match e {
    // 表の見出しの決まり（CellWriter::write_table_header）と列の名前の変更（CellWriter::rename_table_column）が断った理由
    Model(InvalidTable(name, why)) => "表 \{name}: \{why}"
    Model(m) if @view.line_edit_refusal(m) is Some(why) => why
    // ほかの誤りは、形のまま 1 行に詰めて返す
    NoSheet(_) | PartOfArray(_) | Model(_) | KeptFilter(_) | MergeBlocked(_) =>
      @debug.to_string(e)
      .split("\n")
      .map(l => l.trim().to_owned())
      .collect()
      .join("")
  }
}

///|
/// モデルが断った理由を、口の断りにする。
fn refused_of_model(e : @core.ModelError) -> Refused {
  match e {
    NoRule(r) => refused(404, "規則が無い: \{r}")
    OverlappingValidation(a, b) =>
      refused(
        409,
        "範囲 \{a.to_a1()} がほかの入力規則の範囲 \{b.to_a1()} と重なる（1 つのセルに入力規則は 1 つ）",
      )
    EmptyRanges => refused(400, "ranges が空")
    OutOfBounds(m) => refused(400, "範囲がシートの端の外: \{m}")
    NoSheet(name) => refused(404, no_sheet_message(name))
    OverlappingMerge(_, m) =>
      refused(
        409,
        "既にある結合 \{m.to_a1()} と重なる。先に解除する",
      )
    other => unexpected_refusal(@debug.to_string(other))
  }
}

///|
/// 口が想定しないモデルの断り。サーバーの誤りとして 500 にする。
fn unexpected_refusal(what : String) -> Refused {
  refused(500, "編集が想定しない誤りで断られた: \{what}")
}

///|
/// 断る理由に並べる、結合を塞いでいるセルの数の上限。
let merge_blocking_limit : Int32 = 20

///|
/// Calc が断った理由を、口の断りにする。結合を塞ぐもの（MergeBlocked）は 409 で、塞いでいるセルを blocking に
/// 先頭から merge_blocking_limit 個まで添える。
fn refused_of_calc(e : @calc.CalcError) -> Refused {
  match e {
    NoSheet(name) => refused(404, no_sheet_message(name))
    Model(m) => refused_of_model(m)
    MergeBlocked(b) => {
      let why = match b.kind {
        ArrayFormula =>
          "2 つ以上のセルの配列数式かこぼれた範囲に掛かる（blocking は式の持ち主のセル）"
        Filled =>
          "左上のほかのセルに値か式がある。消してから結合する"
      }
      let cells = b.cells[:@cmp.minimum(b.cells.length(), merge_blocking_limit)]
      {
        status: 409,
        message: why,
        extra: {
          "blocking": Json::array(
            cells.iter().map(c => Json::string(c.to_a1())).collect(),
          ),
        },
      }
    }
    PartOfArray(_) | KeptFilter(_) => unexpected_refusal(@debug.to_string(e))
  }
}

///|
/// エージェントの行か列かセルの削除で、範囲が全部消える解決していないコメント lost があるときの断り（409）。
/// open_comments に `[{"id", "sheet", "range"}]` を添える。
fn open_comments_refused(lost : Array[@comment.Comment]) -> Refused {
  let places = lost
    .map(c => {
      "\{c.id} \{@formula.quoted_sheet_name(c.sheet)}!\{c.range.to_a1()}"
    })
    .join("、")
  let items = lost.map(c => {
    let j : Json = {
      "id": Json::string(c.id),
      "sheet": Json::string(c.sheet),
      "range": Json::string(c.range.to_a1()),
    }
    j
  })
  {
    status: 409,
    message: "消す範囲に、解決していないコメントがある（\{places}）。xcel comments で人の頼みを読み、xcel reply で返事をするか xcel resolve で解決にしてから消す。頼みを読んでコメントごと消してよいと分かったときだけ --drop-comments を付ける（HTTP は本文に \"drop_comments\": true）",
    extra: { "open_comments": Json::array(items) },
  }
}
