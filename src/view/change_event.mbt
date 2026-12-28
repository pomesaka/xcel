///|
/// 書き込みの口の返事。口ごとの返事の型の写しで、種類（ChangeKind）と 1 対 1。サーバーの書き込みの口はこれで返事を組み、
/// 返事の本文（to_json）と、版を上げたなら SSE の event（ChangeEvent）の data の両方をここから書く。
#derive(Eq, Debug)
pub(all) enum Change {
  CellValues(SetReply)
  Lines(LinesReply)
  Format(FormatReply)
  Size(SizeReply)
  Merge(MergeReply)
  Sheets(SheetReply)
  Rules(RuleReply)
  Move(MoveReply)
  Hidden(HiddenReply)
  AutoFilter(FilterReply)
  Freeze(FreezeReply)
  Sort(SortReply)
  Fix(FixReply)
  Replace(ReplaceReply)
}

///|
pub fn Change::kind(self : Change) -> ChangeKind {
  match self {
    CellValues(_) => CellValues
    Lines(_) => Lines
    Format(_) => Format
    Size(_) => Size
    Merge(_) => Merge
    Sheets(_) => Sheets
    Rules(_) => Rules
    Move(_) => Move
    Hidden(_) => Hidden
    AutoFilter(_) => AutoFilter
    Freeze(_) => Freeze
    Sort(_) => Sort
    Fix(_) => Fix
    Replace(_) => Replace
  }
}

///|
/// 口の返事の本文。
pub fn Change::to_json(self : Change) -> Json {
  match self {
    CellValues(r) => r.to_json()
    Lines(r) => r.to_json()
    Format(r) => r.to_json()
    Size(r) => r.to_json()
    Merge(r) => r.to_json()
    Sheets(r) => r.to_json()
    Rules(r) => r.to_json()
    Move(r) => r.to_json()
    Hidden(r) => r.to_json()
    AutoFilter(r) => r.to_json()
    Freeze(r) => r.to_json()
    Sort(r) => r.to_json()
    Fix(r) => r.to_json()
    Replace(r) => r.to_json()
  }
}

///|
/// 種類 kind の event の data（返事と同じ形）を読む。番地のずれる編集（Change::shifts_addresses）の event は、版を上げた
/// ときだけ流れて same_rows を必ず持つので、無ければ Err にする。
pub fn Change::of_json(kind : ChangeKind, j : Json) -> Result[Change, String] {
  let read = match kind {
    CellValues => SetReply::of_json(j).map(r => Change::CellValues(r))
    Lines => LinesReply::of_json(j).map(r => Change::Lines(r))
    Format => FormatReply::of_json(j).map(r => Change::Format(r))
    Size => SizeReply::of_json(j).map(r => Change::Size(r))
    Merge => MergeReply::of_json(j).map(r => Change::Merge(r))
    Sheets => SheetReply::of_json(j).map(r => Change::Sheets(r))
    Rules => RuleReply::of_json(j).map(r => Change::Rules(r))
    Move => MoveReply::of_json(j).map(r => Change::Move(r))
    Hidden => HiddenReply::of_json(j).map(r => Change::Hidden(r))
    AutoFilter => FilterReply::of_json(j).map(r => Change::AutoFilter(r))
    Freeze => FreezeReply::of_json(j).map(r => Change::Freeze(r))
    Sort => SortReply::of_json(j).map(r => Change::Sort(r))
    Fix => FixReply::of_json(j).map(r => Change::Fix(r))
    Replace => ReplaceReply::of_json(j).map(r => Change::Replace(r))
  }
  match read {
    Ok(c) if c.shifts_addresses() && c.layout() is None =>
      Err("same_rows が無い")
    _ => read
  }
}

///|
/// 値の書き込みの返事。set と、set と同じ道で書く置き換え（Replace の set）は、画面が同じに受ける。ほかの種類は None。
pub fn Change::cell_values(self : Change) -> SetReply? {
  match self {
    CellValues(r) | Replace({ set: r, .. }) => Some(r)
    _ => None
  }
}

///|
/// 上げた版。
pub fn Change::version(self : Change) -> Int32 {
  match self {
    CellValues(r) => r.version
    Lines(r) => r.version
    Format(r) => r.version
    Size(r) => r.version
    Merge(r) => r.version
    Sheets(r) => r.version
    Rules(r) => r.version
    Move(r) => r.version
    Hidden(r) => r.version
    AutoFilter(r) => r.version
    Freeze(r) => r.version
    Sort(r) => r.version
    Fix(r) => r.version
    Replace(r) => r.set.version
  }
}

///|
/// 番地のずれる編集か。種類で決まる（ChangeKind::shifts_addresses）が、シートの並べ替えはシートの event でもセルの番地を
/// 変えないので外す（same_rows を持たず、画面は元に戻すの歩をそのまま送れる）。
pub fn Change::shifts_addresses(self : Change) -> Bool {
  match self {
    Sheets({ edit: Move(..), .. }) => false
    c => c.kind().shifts_addresses()
  }
}

///|
/// 番地のずれる編集（Change::shifts_addresses）の後の番地の並び。ほかの種類と、版を上げなかった返事は None。
pub fn Change::layout(self : Change) -> RowsLayout? {
  match self {
    Lines(r) => Some(r.layout)
    Move(r) => r.layout
    Sort(r) => r.layout
    Sheets(r) => r.layout
    _ => None
  }
}

///|
/// 版を上げた変更を開いている画面へ流す SSE の event（`event: <種類>`）の data。返事に、書き手の名乗り client（CLI は ""）と、
/// 書いた後のエージェントの変更の書き込みの数 agent_writes を足したもの。結合の event は、結合か解除か（`"op": "merge"|"unmerge"`）も
/// 足す。op は docs/agent-guide.md でエージェントに約束した欄で、change の結合か解除から決まる。
#derive(Eq, Debug)
pub(all) struct ChangeEvent {
  change : Change
  client : String
  agent_writes : Int32
}

///|
pub fn ChangeEvent::to_json(self : ChangeEvent) -> Json {
  let o = match self.change.to_json() {
    Object(o) => o.copy()
    _ => Map([])
  }
  o["client"] = Json::string(self.client)
  o["agent_writes"] = Json::number(self.agent_writes.to_double())
  if self.change is Merge(r) {
    o["op"] = Json::string(merge_op_name(r.change.op()))
  }
  Json::object(o)
}

///|
/// SSE の 1 件の文。種類は change から決める。
pub fn ChangeEvent::frame(self : ChangeEvent) -> String {
  SseEvent::Changed(self.change.kind()).frame(self.to_json())
}

///|
/// 種類 kind の event の data を読む。結合の op が change と食い違えば Err。
pub fn ChangeEvent::of_json(
  kind : ChangeKind,
  j : Json,
) -> Result[ChangeEvent, String] {
  guard j is Object(o) else {
    return Err("data がオブジェクトでない")
  }
  let client = match reply_text(o, "client") {
    Ok(c) => c
    Err(m) => return Err(m)
  }
  let agent_writes = match reply_int(o, "agent_writes") {
    Ok(n) => n
    Err(m) => return Err(m)
  }
  let change = match Change::of_json(kind, j) {
    Ok(c) => c
    Err(m) => return Err(m)
  }
  if change is Merge(r) &&
    o.get("op") != Some(Json::string(merge_op_name(r.change.op()))) {
    return Err("op が結合か解除かと合わない")
  }
  Ok({ change, client, agent_writes, })
}
