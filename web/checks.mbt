///|
/// 入力規則の確かめ（validation_ui.mbt）の返事と答えを待つ間の状態。確かめを待つ間も次のセルで打てるので、
/// 返事は確定した順に届くとは限らず、断りも続けて届く。
priv struct Checks {
  /// 最後に払った確定の番号
  mut paid : Int32
  /// セル（シートと番地）ごとの、最後の確定の番号。確かめの返事か断りの答えで書く前に照らす
  last : Map[String, Int32]
  /// 答えを待つ断りと、どのセルに何を打った断りか。先頭が開いている dialog（1 つの #rule-dialog を使い回すので、1 つずつ開く）。
  /// 見出しの文は開く時点のシートで組むので、文を焼き込まずにセルを持つ
  refusals : Array[(Refusal, Typed, (RefusalAnswer) -> Unit)]
}

///|
fn Checks::new() -> Checks {
  { paid: 0, last: {}, refusals: [], }
}

///|
fn cell_key(sheet : String, at : @core.CellRef) -> String {
  sheet + "!" + at.to_a1()
}

///|
/// シート sheet のセル at を確定した。払った番号を返す（確かめを伴わない確定も払う。後から届く前の確かめの返事で
/// 上書きしないため）。
fn Checks::committed(
  self : Checks,
  sheet : String,
  at : @core.CellRef,
) -> Int32 {
  self.paid += 1
  self.last[cell_key(sheet, at)] = self.paid
  self.paid
}

///|
/// 番号 n の確定が、そのセルの最後の確定か。偽なら、確かめの返事を待つ間に同じセルへ書き直したので、返事と答えで書かない。
fn Checks::is_last(
  self : Checks,
  sheet : String,
  at : @core.CellRef,
  n : Int32,
) -> Bool {
  self.last.get(cell_key(sheet, at)) == Some(n)
}

///|
/// 断りを聞く列に積む。今すぐ開くなら真（ほかの断りの dialog が開いていない）。
fn Checks::asked(
  self : Checks,
  r : Refusal,
  typed : Typed,
  on_answer : (RefusalAnswer) -> Unit,
) -> Bool {
  self.refusals.push((r, typed, on_answer))
  self.refusals.length() == 1
}

///|
/// 開いていた断りに答えた。次に開く断りを返す。
fn Checks::answered(
  self : Checks,
) -> (Refusal, Typed, (RefusalAnswer) -> Unit)? {
  if !self.refusals.is_empty() {
    self.refusals.remove(0) |> ignore
  }
  self.refusals.get(0)
}
