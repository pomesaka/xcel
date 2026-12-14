///|
/// POST /api/read。本文は @view.ReadQuery の JSON（@view.parse_read_query）で、返事は CLI の読むコマンドと同じ形
/// （@view.answer）。保存していない書き込みも入った今の値で答える。CLI は、渡したブックをこのサーバーが開いていれば、
/// ファイルの代わりにここへ聞く（cmd/xcel の run_read）。
fn read_reply(state : State, edits : Edits, body : String) -> (Int32, Json) {
  let j = @json.parse(body) catch {
    _ => return (400, error_json("本文が JSON でない"))
  }
  let query = match @view.parse_read_query(j) {
    Ok(q) => q
    Err(m) => return (400, error_json(m))
  }
  // cf は塗りを規則の範囲のセルの数だけ評価するので、同じ版の同じ問いには前の答えを返す
  let key = if query is Cf(_) {
    Some(query.to_json().stringify())
  } else {
    None
  }
  let memo = state.memo(edits.version.now)
  match (key, memo.cf_answer) {
    (Some(k), Some((q, reply))) if q == k => return (200, reply)
    _ => ()
  }
  let reply = @view.answer(
    query,
    state.read_source(written=edits.version.now > 0),
  ) catch {
    @view.ReadError(m) => return (400, error_json(m))
  }
  if key is Some(k) {
    memo.cf_answer = Some((k, reply))
  }
  (200, reply)
}

///|
/// 読む口の答えを作るのに要るもの。計算の評価器と印は、呼んだときの state.calc から引く（シートの編集で作り直すため）。
fn State::read_source(self : State, written~ : Bool) -> @view.ReadSource {
  let (shared_anchor, rule_extensions, warnings) = match self.opened {
    File(book~, ..) =>
      (
        fn(index : Int32, at : @core.CellRef) -> @core.CellRef? {
          // 共有の式の組は、開いたときの番地とセルで持つ。開いてから 1 度でも書いたら（版が上がったら）引かない。
          // 書いたセル、行の編集、移動、並べ替えの後は、番地の組が今のセルに合わず、正しそうな誤った shared_from になる
          if written {
            None
          } else {
            book.shared_formula(index, at).map(sf => sf.anchor)
          }
        },
        fn(name : String) -> Bool raise { book.rule_extensions(name) },
        book.warnings(),
      )
    Built(_) => (fn(_, _) { None }, fn(_) { false }, [])
  }
  {
    origin: Server,
    book: self.book,
    cf_evaluator: name => self.calc.cf_evaluator(name),
    validation_evaluator: name => self.calc.validation_evaluator(name),
    is_spilled: (name, at) => self.calc.is_spilled(name, at),
    circular: () => self.calc.circular().map(k => (k.sheet, k.at)),
    computed: (name, at) => self.calc.computed(name, at),
    shared_anchor,
    rule_extensions,
    warnings,
    hyperlinks: name => opened_links(self.opened, name),
    drawing: name => {
      match self.opened {
        File(book~, ..) => book.drawing(name)
        Built(_) => None
      }
    },
    unplaced_media: () => {
      match self.opened {
        File(book~, ..) => book.unplaced_media()
        Built(_) => []
      }
    },
  }
}
