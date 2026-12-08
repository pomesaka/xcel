///|
/// Edit が中に持つ、打っている間の部品（関数の名前の候補、差し込んでいる参照、衝突）と、衝突の書き手。
/// web が字面で組むので pub(all) にする。DOM と JSON を読む関数は web に残す（clash_ui.mbt の clash_of_event、clash_text）。

///|
/// 出している候補。start は式の中の語の始まり、active は選んでいる候補の番号。
#derive(Eq, Debug)
pub(all) struct Suggest {
  start : Int32
  names : Array[String]
  active : Int32
}

///|
/// 出している候補。閉じているか、Esc で閉じた後なら None。
pub fn SuggestView::shown(self : SuggestView) -> Suggest? {
  match self {
    Shown(s) => Some(s)
    Off | Hidden => None
  }
}

///|
/// 今の文字の候補 found（語の始まり, 名前）から、次に出す候補の面。Esc で閉じた後（Hidden）は、次に打つまで出さない。
/// 前と同じ名前の一覧なら選んでいる番号を残し、違えば先頭を選ぶ。
pub fn SuggestView::refresh(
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
pub fn Suggest::step(self : Suggest, d : Int32) -> Suggest {
  let n = self.names.length()
  { ..self, active: (self.active + d + n) % n, }
}

///|
/// 差し込んでいる参照。start と end は式の文字の中の位置（UTF-16）で、anchor は範囲の起点、corner は動かす角。
#derive(Eq, Debug)
pub(all) struct PointEdit {
  start : Int32
  end : Int32
  anchor : @core.CellRef
  corner : @core.CellRef
}

///|
/// 打っているセルを、ほかの書き手が書いたこと。
#derive(Eq, Debug)
pub(all) struct EditClash {
  sheet : String
  at : @core.CellRef
  /// 最後に書いた書き手
  author : Author
  /// 届いた今の中身（最後に届いた written の after か、断りの now）
  now : @view.Entry
  /// 人が札を見たか。確定で expect に付ける中身はここから決まる（commit_expect）
  seen : ClashSeen
}

///|
/// 人が札を見たか。札が出た後に人が打っている文を変えていれば、札を見て打ち続けたとみなし、次の確定は上書きにする。
/// 文を変えずに確定が来たら（change が確定の直前に届いた）、人は札を見ていないので、1 回だけ断る。
/// 文が変わったかは、入力欄の input のイベントと、人の操作で文を書き換える put_typed（参照の差し込み、F4、関数の候補）で見る。
/// WHY キーでなく文で決める: IME の変換中のキー、Dead、caret だけを動かす矢印は、文を変えずに打てる。IME の確定だけ、
/// caret を動かしただけで Enter を押すと、札を見ないまま上書きする
#derive(Eq, Debug)
pub(all) enum ClashSeen {
  /// 札が出てから、打っている文が札の出たときの文（2 つ目）のまま。確定はこの中身（札が出る前に人が見ていた中身）を
  /// expect に付けて送り、今の中身と違うのでサーバーが断る
  Unseen(@view.Entry, String)
  /// 札が出てから打っている文を変えたか、1 回断られた。確定は今の中身（now）を expect に付けて上書きする
  Seen
}

///|
/// 入力欄の input のイベントの後の衝突。打っている文 typed が札の出たときの文と違えば、見たことにする。
/// IME の確定は文が同じでも input を出すので、イベントでなく文を比べる。
pub fn EditClash::on_input(self : EditClash, typed : String) -> EditClash {
  match self.seen {
    Unseen(_, shown) if shown != typed => { ..self, seen: Seen, }
    _ => self
  }
}

///|
/// 確定で expect に付ける中身。
pub fn EditClash::commit_expect(self : EditClash) -> @view.Entry {
  match self.seen {
    Unseen(e, _) => e
    Seen => self.now
  }
}

///|
/// 断られた後の衝突。断りで人は札を見たので、次の確定は今の中身を expect にして上書きする。
pub fn EditClash::refused(self : EditClash, now : @view.Entry) -> EditClash {
  { ..self, now, seen: Seen, }
}

///|
/// 衝突のあるセルの確定。typed は打った文（断られたら、この文のまま編集に戻る）。
#derive(Eq, Debug)
pub(all) struct ClashCommit {
  clash : EditClash
  typed : String
}

///|
/// 変えた書き手の種類。自分のほかの、CLI（エージェント）かほかの画面。
#derive(Eq, Debug)
pub(all) enum Author {
  Cli
  OtherScreen
}

///|
/// 帯の文の頭の、書き手の言い方。CLI は人も打てるが、画面を開いている間に CLI で書くのはほとんど Claude Code なので、
/// 「Claude」と書く。「CLI」と書くと、人は CLI が何かを知らず、書いたのが Claude Code だと分からないため。
pub fn Author::label(self : Author) -> String {
  match self {
    Cli => "Claude が"
    OtherScreen => "ほかの画面で"
  }
}
