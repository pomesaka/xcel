///|
/// 書き込みの口の断り。status は HTTP の状態の番号。返事は `{"error": message}` に extra の欄を足した JSON（Refused::to_json）。
/// extra は断りに添える欄で、今は結合の口の blocking（塞いでいるセル）だけが使う。
priv struct Refused {
  status : Int32
  message : String
  extra : Map[String, Json]
}

///|
/// 添える欄の無い断り。断りはこれで組む（extra を足す結合の口だけが字面で組む）。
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
    other =>
      refused(
        500,
        "規則の編集が想定しない誤りで断られた: \{@debug.to_string(other)}",
      )
  }
}
