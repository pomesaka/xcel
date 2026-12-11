///|
/// 画面の、打つ先のセル（sel.cursor）の編集の状態と、その出来事の関数。
/// web の App から分けて別のパッケージに置くのは、Edit と EditMode と Typing を外から組めなくするため（pub で pub(all) で
/// ない型は、外のパッケージから match と欄の読み出しはできるが、構成子と字面で組めない）。web は出来事の関数の返した値でしか
/// app.edit を置き換えられないので、中身を待つ印や衝突を、出来事の関数を通さずに書き換えることが型検査で止まる。
/// editor と数式バーの DOM は、呼ぶ側（web の control.mbt と各 _ui）が返された結果に従って書く。

///|
/// 打つ先のセルの編集。不変で、出来事の関数が返した値で置き換える。
/// 入力規則の確かめの返事を待つ間も、次のセルで打てる（打った文字を捨てると、Enter の後を待たずに続けて打った値が消える）。
/// 確かめの答えで編集に戻る reopen は、ほかのセルで打っている編集を奪わない（None）。
#derive(Eq, Debug)
pub struct Edit {
  mode : EditMode
}

///|
/// 打っているか。
#derive(Eq, Debug)
pub enum EditMode {
  Idle
  Typing(Typing)
}

///|
/// 打っている間の状態。編集にしか意味の無い欄（差し込んでいる参照、関数の名前の候補、衝突、中身を待つ印）はここにだけ置く。
#derive(Eq, Debug)
pub struct Typing {
  place : EditPlace
  /// 中身が届く前に、今の中身からの編集（F2、ダブルクリック、数式バーに打つ）を始めた。届いたら中身を前へ足して下ろす。
  /// 立っている間は確定を待つ（届いた中身の前に足す前に書くと、打った文字だけが書かれる）
  waiting : Bool
  /// 式に差し込んでいる参照（web の point_ui.mbt）。打つと捨てる
  point : PointEdit?
  /// 格子を押して参照を差し込み、ボタンを押したままの間。ドラッグで差し込んだ範囲を広げる
  held : Bool
  /// 関数の名前の候補（web の suggest_ui.mbt）
  suggest : SuggestView
  /// 打っているセルを、ほかの書き手が書いたこと（web の clash_ui.mbt）
  clash : EditClash?
}

///|
/// どこで打っているか。
#derive(Eq, Debug)
pub(all) enum EditPlace {
  /// セルで打つ
  Cell(arrows~ : Arrows)
  /// 数式バーで打つ。矢印は caret を動かす
  Bar
}

///|
/// セルで打つ間の矢印キー。
#derive(Eq, Debug)
pub(all) enum Arrows {
  /// 参照を差し込む。セルに打って始めた編集（Excel の「入力」）
  Point
  /// caret を動かす。F2、ダブルクリック、規則の断りから戻った編集（Excel の「編集」）
  Caret
}

///|
/// 関数の名前の候補の面。
#derive(Eq, Debug)
pub(all) enum SuggestView {
  Off
  Shown(Suggest)
  /// Esc で閉じた。次に打つまで出さない
  Hidden
}

///|
/// 確定で何をするか。
#derive(Eq, Debug)
pub(all) enum CommitStep {
  /// 中身が届くまで待つ（確定しない）
  Wait
  /// 書く。打っている間にほかの書き手がこのセルを書いていれば、打ち始めた中身を expect に付けて送る
  Send(ClashCommit?)
  /// 入力規則をサーバーで確かめてから書く
  Check(ClashCommit?)
}

///|
/// 編集していない。
pub fn Edit::new() -> Edit {
  { mode: Idle, }
}

///|
fn Typing::new(
  place : EditPlace,
  waiting~ : Bool = false,
  clash~ : EditClash? = None,
) -> Typing {
  { place, waiting, point: None, held: false, suggest: Off, clash, }
}

///|
/// 打っているか。
pub fn Edit::is_typing(self : Edit) -> Bool {
  self.mode is Typing(_)
}

///|
/// 打っている間の状態。打っていなければ None。
pub fn Edit::typing(self : Edit) -> Typing? {
  match self.mode {
    Typing(t) => Some(t)
    Idle => None
  }
}

///|
/// 編集を始める（F2、ダブルクリック）。keep なら今の中身から、そうでなければ空から。ready は中身が届いているか。
/// 打っている間のダブルクリックは、矢印を caret に戻して中身から打ち直す。
pub fn Edit::start(self : Edit, keep~ : Bool, ready~ : Bool) -> Edit? {
  let wait = keep && !ready
  let t = match self.mode {
    Idle => Typing::new(Cell(arrows=Caret), waiting=wait)
    Typing(t) => { ..t, place: Cell(arrows=Caret), waiting: t.waiting || wait, }
  }
  Some({ mode: Typing(t), })
}

///|
/// editor か数式バー（from_bar）の文字が text に変わった。編集していなければ、打った文字から始める。
/// セルに打つのは中身を置き換え、数式バーに打つのは中身を直す（届いていなければ、届いた中身の後ろへ足すので待つ）。
/// 打った文字で、差し込んでいた参照は終わり、Esc で閉じた候補はまた出す。
pub fn Edit::typed(
  self : Edit,
  from_bar~ : Bool,
  ready~ : Bool,
  text~ : String,
) -> Edit {
  match self.mode {
    Idle => {
      let place = if from_bar { Bar } else { Cell(arrows=Point) }
      { mode: Typing(Typing::new(place, waiting=from_bar && !ready)), }
    }
    Typing(t) => {
      let suggest = if t.suggest is Hidden { Off } else { t.suggest }
      { mode: Typing({ ..t.text_changed(text), point: None, suggest, }), }
    }
  }
}

///|
/// 打つ先の中身が届いた。待っていた編集なら待つのをやめ、届いた中身を前へ足す欄（打っていた所）を返す。
pub fn Edit::arrived(self : Edit) -> (Edit, EditPlace?) {
  match self.mode {
    Typing(t) if t.waiting =>
      ({ mode: Typing({ ..t, waiting: false, }), }, Some(t.place))
    _ => (self, None)
  }
}

///|
/// シート sheet のセル at に、打った文字 text を確定する。needs_check は書く前に規則を確かめるか（web の CellLoad::needs_check）。
/// 次の状態は、待つならそのまま。そうでなければ打つのをやめる。
pub fn Edit::commit(
  self : Edit,
  needs_check~ : Bool,
  sheet~ : String,
  at~ : @core.CellRef,
  text~ : String,
) -> (Edit, CommitStep) {
  let clash = match self.mode {
    Typing({ waiting: true, .. }) => return (self, Wait)
    Typing({ clash: Some(c), .. }) if c.sheet == sheet && c.at == at =>
      Some({ clash: c, typed: text, })
    _ => None
  }
  ({ mode: Idle, }, if needs_check { Check(clash) } else { Send(clash) })
}

///|
/// 確定したセルの編集に、打った文字のまま戻る（断りの Retry、衝突の確定の断り）。打っている間の衝突 clash も戻す。
/// 戻った編集の矢印は caret を動かす。ほかのセルで打ち始めていたら、その編集を奪わない（None）。
/// same_sheet は、確定したセルのシートを今も開いているか。別のシートへ移っていたら戻らない（None）。
pub fn Edit::reopen(
  self : Edit,
  clash~ : EditClash? = None,
  same_sheet~ : Bool,
) -> Edit? {
  guard same_sheet && self.mode is Idle else { return None }
  Some({ mode: Typing(Typing::new(Cell(arrows=Caret), clash~)), })
}

///|
/// 編集をやめた（Esc、確定、打つ先の行か列が消えた）。
pub fn Edit::ended(_ : Edit) -> Edit {
  { mode: Idle, }
}

///|
/// シートを開き直した。打っていた編集は捨てる（残すと、届いた中身と打った文字を、開いたシートのセルの編集として
/// 受けてしまう）。
pub fn Edit::sheet_opened(self : Edit) -> Edit {
  self.ended()
}

///|
/// 打っている間なら、出来事の関数 f で打っている状態を置き換える。打っていなければそのまま。
pub fn Edit::update_typing(self : Edit, f : (Typing) -> Typing) -> Edit {
  match self.mode {
    Typing(t) => { mode: Typing(f(t)), }
    Idle => self
  }
}

///|
/// 式に参照 point を差し込んだ（None は、F4 で `$` を回して差し込みを終えた）。
pub fn Typing::pointed(self : Typing, point : PointEdit?) -> Typing {
  { ..self, point, }
}

///|
/// 格子を押して参照を差し込み、ボタンを押した（held が真）か、離した。押したままのドラッグは差し込んだ範囲を広げる。
pub fn Typing::pressed(self : Typing, held : Bool) -> Typing {
  { ..self, held, }
}

///|
/// 候補の面を view にした（作り直し、↑↓、Esc）。
pub fn Typing::suggested(self : Typing, view : SuggestView) -> Typing {
  { ..self, suggest: view, }
}

///|
/// 候補を確定した。打っている語を名前に置き換えたので、候補を閉じ、差し込みを終える。
pub fn Typing::accepted(self : Typing) -> Typing {
  { ..self, suggest: Off, point: None, }
}

///|
/// 打っている文が text に変わった（打つ、参照の差し込み、F4、候補の確定）。衝突の札が出た後に変えたら、札を見たことにする。
pub fn Typing::text_changed(self : Typing, text : String) -> Typing {
  { ..self, clash: self.clash.map(c => c.on_input(text)), }
}

///|
/// ほかの書き手の change で、打っているセルの衝突が clash になった。
pub fn Typing::clashed(self : Typing, clash : EditClash?) -> Typing {
  { ..self, clash, }
}

///|
/// 打つ先の中身を読めなかった。中身を待っていた編集（F2、数式バーに打つ）は、打った文字だけを中身として確定させないために
/// やめ、やめたかを返す（外は editor を閉じて知らせる）。セルに打って置き換えている編集は、中身に依らないので続ける。
pub fn Edit::unread(self : Edit) -> (Edit, Bool) {
  match self.mode {
    Typing({ waiting: true, .. }) => ({ mode: Idle, }, true)
    _ => (self, false)
  }
}
