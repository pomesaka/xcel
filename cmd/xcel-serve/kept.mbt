///|
/// サーバーが持つ、元に戻すための控えの種類ごとの数と、番地のずれる編集の控え（Edits.shifts）の数。画面の元に戻すの
/// 深さより多くしておく。
/// WHY 限る: 列の削除の控えは、消えた列の全部の行のセルを持つ
const KEPT_FOR_UNDO : Int32 = 100

///|
/// 元に戻すための控えの 1 件。版 version の操作の後に積む。範囲の移動は、記録（Records）と移動（Moved）の 2 件を積む。
priv struct Kept {
  version : Int32
  part : KeptPart
}

///|
/// 控えの中身。上限（KEPT_FOR_UNDO）は種類ごとに数え、超えたらその種類の一番古いものを捨てる。
priv enum KeptPart {
  /// 人の値の書き込み、範囲の移動、並べ替えの前の変更の記録。元に戻す本文の undoes で引く
  Records(RecordSnapshot)
  /// 範囲の移動の控え。元に戻す本文の moved で引く
  Moved(Moved)
  /// 行か列の削除の控え。元に戻す本文の deleted で引く
  Deleted(Deletion)
}

///|
/// 控えの種類。上限を数える単位で、引くときと捨てるときの印。
#derive(Eq)
priv enum KeptKind {
  KeptRecords
  KeptMove
  KeptDeletion
}

///|
fn KeptPart::kind(self : KeptPart) -> KeptKind {
  match self {
    Records(_) => KeptRecords
    Moved(_) => KeptMove
    Deleted(_) => KeptDeletion
  }
}

///|
/// 控えを積む。その種類が KEPT_FOR_UNDO 件を超えたら、その種類の一番古いものを捨てる。
fn Edits::keep(self : Edits, version : Int32, part : KeptPart) -> Unit {
  self.kept.push({ version, part, })
  let kind = part.kind()
  if self.kept.iter().filter(k => k.part.kind() == kind).count() > KEPT_FOR_UNDO {
    guard self.kept.search_by(k => k.part.kind() == kind) is Some(i) else {
      return
    }
    self.kept.remove(i) |> ignore
  }
}

///|
/// 版 version の控えのうち、pick が取り出せる最初のもの。
fn[T] Edits::find_kept(
  self : Edits,
  version : Int32,
  pick : (KeptPart) -> T?,
) -> T? {
  for k in self.kept {
    if k.version == version && pick(k.part) is Some(t) {
      return Some(t)
    }
  }
  None
}

///|
/// 版 version の記録の控え。
fn Edits::kept_records(self : Edits, version : Int32) -> RecordSnapshot? {
  self.find_kept(version, p => if p is Records(r) { Some(r) } else { None })
}

///|
/// 版 version の移動の控え。
fn Edits::kept_move(self : Edits, version : Int32) -> Moved? {
  self.find_kept(version, p => if p is Moved(m) { Some(m) } else { None })
}

///|
/// 版 version の削除の控え。
fn Edits::kept_deletion(self : Edits, version : Int32) -> Deletion? {
  self.find_kept(version, p => if p is Deleted(d) { Some(d) } else { None })
}

///|
/// 版 version の、種類 kind の控えを捨てる。
fn Edits::forget(self : Edits, version : Int32, kind : KeptKind) -> Unit {
  self.kept.retain(k => !(k.version == version && k.part.kind() == kind))
}
