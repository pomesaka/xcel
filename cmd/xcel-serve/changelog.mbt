///|
/// 書き手の 1 人（人か、エージェント）の変更の記録。人の記録は GET /api/changes で、エージェントの記録は
/// GET /api/agent-changes で相手に見せる。2 つは同じ決まりで、書き手の向きだけが逆。
/// - セルは、最初に書く直前の中身を before に残す（2 回目からは最初の before のまま。track）。最後に書いた書き込みの版も
///   残し、画面と changes の読み手は同じ版のセルを 1 回の書き込みとしてまとめる
/// - 今の中身が before に戻ったセル（書いてから元に戻した）は一覧に出さない（pending_changes）。記録からは捨てない。
///   削除、移動、並べ替え、値の書き込みを元に戻すときは、操作の前に控えた記録をそのまま書き戻す（restore）。
///   控えが無いとき（keep_records）だけ、元に戻した操作が触ったセルのうち中身が before と同じ記録を捨てる。
///   中身が before と同じかで捨てると、ほかの操作（列の挿入で式の範囲が広がった、など）でたまたま同じになっていた
///   記録まで消え、その操作を元に戻したときに戻らない
/// - 相手が上書きしたセルは外れる（forget。人の中身が残っているかでなく、最後に書いたのが誰かで決める）
/// - 消した行、列、セルの帯は removed に入れ、行の編集とシートの編集には両方の記録を同じに合わせる
priv struct ChangeLog {
  /// 書いたセルの、最初に書く直前の中身と、最後に書いた版
  cells : Map[@calc.CellKey, Tracked]
  /// 消した行、列、セルの帯。古いものから並ぶ。記録を消すと空になり、削除を元に戻すとその件が消える
  removed : Array[Removal]
}

///|
/// 記録の 1 セル。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Tracked {
  /// 記録を消してから最初に書く直前の中身（式なら式の種類も。一覧から元に戻す人が、元の種類で書き戻すのに使う）
  before : @view.RecordedEntry
  /// 記録を消してからこのセルを変えた操作を、WriteOp::then で合わせたもの。一覧から元に戻せるかを画面が決める
  op : @view.WriteOp
  /// このセルを最後に書いた書き込みが上げた後の版（Edits.version）。1 回の書き込みで版はちょうど 1 上がるので、
  /// 同じ版のセルは 1 回の書き込みで変わった。削除の Removal.version と同じ数え方
  version : Int32
}

///|
fn ChangeLog::new() -> ChangeLog {
  { cells: Map([]), removed: [], }
}

///|
/// 記録を消す（changes の clear と、画面の「一覧を空にする」）。
fn ChangeLog::clear(self : ChangeLog) -> Unit {
  self.cells.clear()
  self.removed.clear()
}

///|
/// 書き手。x-xcel-client を名乗った画面は人、名乗らない CLI はエージェント。client は画面の名乗りで、版を上げる event の
/// data に付け、画面が自分の書き込みかを見分ける。
/// Human の client は空でない（空の名乗りは、画面が CLI の書き込みとして光らせる）。作るのは Writer::of_header だけ。
// derive はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Writer {
  Human(client~ : String)
  Agent
}

///|
/// 要求の x-xcel-client のヘッダーから書き手を決める。無いか空ならエージェント。要求ごとに main で 1 回だけ呼ぶ。
fn Writer::of_header(client : String?) -> Writer {
  match client {
    None | Some("") => Agent
    Some(c) => Human(client=c)
  }
}

///|
/// event の data の client。エージェントは ""（画面は空の名乗りを、ほかの書き手として光らせる）。
fn Writer::client(self : Writer) -> String {
  match self {
    Human(client~) => client
    Agent => ""
  }
}

///|
/// 書き手 writer の（自分の記録, 相手の記録）。書いたセルは自分の記録に入れ、相手の記録から外す。
fn Edits::logs(self : Edits, writer : Writer) -> (ChangeLog, ChangeLog) {
  match writer {
    Human(..) => (self.human, self.agent)
    Agent => (self.agent, self.human)
  }
}

///|
/// 書き手 writer がセル key を書いた。相手の記録から外し（値が同じでも外す。最後に書いたのが誰かで決める）、
/// 中身が変わったなら（changed）自分の記録に書く直前の中身 before と、操作の種類 op と、書き込みが上げる版 version を残す。
/// 中身が変わらなくても、自分の記録にあるセルなら操作を合わせる。
/// 1 つのセルは、最後に書いた書き手の記録だけにある。
fn Edits::wrote(
  self : Edits,
  writer : Writer,
  key : @calc.CellKey,
  before : @view.RecordedEntry,
  op~ : @view.WriteOp,
  changed~ : Bool,
  version~ : Int32,
) -> Unit {
  let (mine, theirs) = self.logs(writer)
  theirs.cells.remove(key)
  if changed {
    mine.track(key, before, op~, version~)
  } else if mine.cells.get(key) is Some(t) {
    // 中身は変えず書式だけを変えた（値の同じ日付を打ち直して形式が付いた）。記録の行（版）は動かさず、操作だけを合わせる。
    // 合わせないと、一覧から元に戻すが値だけを戻し、書式が残る
    mine.cells[key] = { ..t, op: t.op.then(op), }
  }
}

///|
/// 両方の記録。行の編集、シートの編集、元に戻した後の掃除のように、書き手に関わらず同じに合わせるときに使う。
fn Edits::both_logs(self : Edits) -> Array[ChangeLog] {
  [self.human, self.agent]
}

///|
/// 書き込みが触るセルの、両方の記録の書き込みの前の中身（記録に無ければ None）。行の削除、範囲の移動、並べ替えを
/// 元に戻すときに restore で書き戻し、元に戻した後の記録を書き込みの前と同じにする（元に戻した書き込みが一覧に
/// 新しい変更として残らず、元の書き込みの行も分かれない）。番地は書き込みの前のもので、元に戻した後の番地と同じ。
priv struct RecordSnapshot {
  /// 控えた範囲（シートと範囲）。書き戻すとき、この中で cells に無い記録は外す
  areas : Array[(String, @core.Range)]
  cells : Array[(@calc.CellKey, Tracked?, Tracked?)]
}

///|
/// 両方の記録の、areas（シートと範囲）の中のセルと、keys のセルの今の中身を控える。
fn Edits::snapshot(
  self : Edits,
  areas : Array[(String, @core.Range)],
  keys~ : Array[@calc.CellKey] = [],
) -> RecordSnapshot {
  let seen : Map[@calc.CellKey, Unit] = Map([])
  for k in keys {
    seen[k] = ()
  }
  for log in self.both_logs() {
    for k, _ in log.cells {
      if areas.iter().any(a => k.sheet == a.0 && a.1.contains(k.at)) {
        seen[k] = ()
      }
    }
  }
  {
    areas,
    cells: seen
    .keys()
    .map(k => (k, self.human.cells.get(k), self.agent.cells.get(k)))
    .collect(),
  }
}

///|
/// 控えた記録を書き戻す。控えた後に記録から消えたセルは戻し、控えたときに無かったセルは記録から外す。
fn Edits::restore(self : Edits, snap : RecordSnapshot) -> Unit {
  for log in self.both_logs() {
    let inside = log.cells
      .keys()
      .filter(k => {
        snap.areas.iter().any(a => k.sheet == a.0 && a.1.contains(k.at))
      })
      .collect()
    for k in inside {
      log.cells.remove(k)
    }
  }
  let put = (log : ChangeLog, key : @calc.CellKey, t : Tracked?) => {
    match t {
      Some(t) => log.cells[key] = t
      None => log.cells.remove(key)
    }
  }
  for c in snap.cells {
    put(self.human, c.0, c.1)
    put(self.agent, c.0, c.2)
  }
}

///|
/// 控えのうち keys のセルだけ。値の書き込みを元に戻すとき、書き戻したセルの記録だけを戻すのに使う（その後にほかの書き手が
/// 変えて書かなかったセルは、今の記録のままにする）。
fn RecordSnapshot::only(
  self : RecordSnapshot,
  keys : Array[@calc.CellKey],
) -> RecordSnapshot {
  let wanted = @hashset.HashSet::from_array(keys)
  { areas: [], cells: self.cells.filter(c => wanted.contains(c.0)), }
}

///|
/// セル key が控えの範囲かセルに入るか。
fn RecordSnapshot::covers(self : RecordSnapshot, key : @calc.CellKey) -> Bool {
  self.areas.iter().any(a => key.sheet == a.0 && a.1.contains(key.at)) ||
  self.cells.iter().any(c => c.0 == key)
}

///|
/// 元に戻せる値の書き込み、範囲の移動、並べ替えで控えた記録。version は操作の後の版で、元に戻す本文の undoes に入れる。
priv struct KeptRecords {
  version : Int32
  records : RecordSnapshot
}

///|
/// 版 version の操作の前の記録 records を控える。undoes が元に戻す操作の版なら、先にその操作の前の記録を
/// 書き戻し（only があれば、その中のセルの記録だけ）、控えを捨てる。控えが無いとき（起動し直した、KEPT_FOR_UNDO 件より古い）と、操作の後に番地のずれる
/// 編集があったとき（base を外した本文。控えの番地が合わない）は、書き戻せないので、この操作が触ったセル（records の範囲と
/// セル。only があればその中）のうち、今の中身 now が before と同じ記録を捨てる。
/// WHY 控えが無いときだけ捨てる: 控えがあれば操作の前の記録そのものに戻せる。中身で捨てると、ほかの操作でたまたま before と
/// 同じになっていた記録まで消える（ChangeLog の説明）。控えが無いと、残した記録は一覧に出ないまま、後で相手がそのセルを
/// 変えたときにこの書き手の変更として出る
/// 元に戻す操作も控える（元に戻した返事の undo を送るやり直しで、元に戻す前の記録に戻す）。
fn Edits::keep_records(
  self : Edits,
  version : Int32,
  records : RecordSnapshot,
  undoes~ : Int32?,
  only~ : Array[@calc.CellKey]? = None,
  now~ : (@calc.CellKey) -> @view.Entry?,
) -> Unit {
  let found = undoes.bind(v => {
    self.kept_records.search_by(k => k.version == v && self.same_layout(v))
  })
  match (undoes, found) {
    (_, Some(k)) => {
      let records = match only {
        Some(keys) => self.kept_records[k].records.only(keys)
        None => self.kept_records[k].records
      }
      self.restore(records)
      self.kept_records.remove(k) |> ignore
    }
    (Some(_), None) => {
      let touched = match only {
        Some(keys) => records.only(keys)
        None => records
      }
      for log in self.both_logs() {
        let back = log.cells
          .iter()
          .filter(p => {
            touched.covers(p.0) && now(p.0) == Some(p.1.before.entry())
          })
          .map(p => p.0)
          .collect()
        for k in back {
          log.cells.remove(k)
        }
      }
    }
    (None, None) => ()
  }
  // 同じ版の控えは、後のもので置き換える。移動と並べ替えを元に戻す本文の restore は、同じ版の set（apply_restore）として
  // 先に控えを積むが、移動と並べ替えの控えはその前に取ってあり、restore のセルも含む。残すと、やり直し（undoes がこの版）が
  // 先に積んだ restore の控えを拾い、移動が触ったほかのセルの記録を書き戻さない
  self.kept_records.retain(k => k.version != version)
  self.kept_records.push({ version, records, })
  if self.kept_records.length() > KEPT_FOR_UNDO {
    self.kept_records.remove(0) |> ignore
  }
}
