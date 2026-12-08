///|
/// 打つ先のセル（sel.cursor）の編集。Idle 以外は、そのセルに結び付く。
/// 編集にしか意味の無い欄（差し込んでいる参照、関数の名前の候補、衝突、中身を待つ印）は Typing の中にだけ置く。
/// 出来事は、今の状態と入力から次の状態を返す関数（Edit の start、typed、arrived、commit、answered、reopen、
/// ended、sheet_opened と、打っている間の Typing の pointed、pressed、suggested、text_changed、clashed）にし、
/// 状態はそれが返した値で置き換える（Typing の欄は不変）。app.edit に構成子を直に書かない（scripts/lint.sh の edit が止める。
/// Typing から出る道で、待っている確かめ（Typing.checking）を Checking へ戻し忘れる）。
/// FIXME: 確かめが 2 つ同時に走る（checking のまま規則のあるセルを確定した）と、先の返事で Checking が下りる。
/// 待っている確かめの数を持たないため（前の Bool の組の作りでも同じだった）。Checking と Typing.checking に数を持たせて直す
/// editor と数式バーの DOM は、呼ぶ側（control.mbt と各 _ui）が返された結果に従って書く。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Edit {
  Idle
  /// 確定した値の入力規則を、サーバーで確かめている（返事か、断りの dialog の答えまで）。この間は編集を始めず、打っても捨てる
  /// （答えが打ったセルへ選択を戻すので、次のセルに打っていた文字が別のセルに書かれるのを防ぐ）
  Checking
  Typing(Typing)
}

///|
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Typing {
  place : EditPlace
  /// 中身が届く前に、今の中身からの編集（F2、ダブルクリック、数式バーに打つ）を始めた。届いたら中身を前へ足して下ろす。
  /// 立っている間は確定を待つ（届いた中身の前に足す前に書くと、打った文字だけが書かれる）
  waiting : Bool
  /// 式に差し込んでいる参照（point_ui.mbt）。打つと捨てる
  point : PointEdit?
  /// 格子を押して参照を差し込み、ボタンを押したままの間。ドラッグで差し込んだ範囲を広げる
  held : Bool
  /// 関数の名前の候補（suggest_ui.mbt）
  suggest : SuggestView
  /// 打っているセルを、ほかの書き手が書いたこと（clash_ui.mbt）
  clash : EditClash?
  /// 別の確定の入力規則を、まだサーバーで確かめている（Checking から衝突の断りで編集に戻った）。この編集を確定しても
  /// Checking に戻り、返事（answered）までは新しく編集を始めない
  checking : Bool
}

///|
/// どこで打っているか。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum EditPlace {
  /// セルで打つ
  Cell(arrows~ : Arrows)
  /// 数式バーで打つ。矢印は caret を動かす
  Bar
}

///|
/// セルで打つ間の矢印キー。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Arrows {
  /// 参照を差し込む。セルに打って始めた編集（Excel の「入力」）
  Point
  /// caret を動かす。F2、ダブルクリック、規則の断りから戻った編集（Excel の「編集」）
  Caret
}

///|
/// 関数の名前の候補の面。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum SuggestView {
  Off
  Shown(Suggest)
  /// Esc で閉じた。次に打つまで出さない
  Hidden
}

///|
/// 確定で何をするか。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum CommitStep {
  /// 中身が届くまで待つ（確定しない）
  Wait
  /// 書く。打っている間にほかの書き手がこのセルを書いていれば、打ち始めた中身を expect に付けて送る
  Send(ClashCommit?)
  /// 入力規則をサーバーで確かめてから書く
  Check(ClashCommit?)
}

///|
fn Typing::new(
  place : EditPlace,
  waiting~ : Bool = false,
  clash~ : EditClash? = None,
  checking~ : Bool = false,
) -> Typing {
  { place, waiting, point: None, held: false, suggest: Off, clash, checking, }
}

///|
/// 編集を始める（F2、ダブルクリック）。keep なら今の中身から、そうでなければ空から。ready は中身が届いているか。
/// 確かめている間は始めない（None。確かめを待ちながら打っている間も同じ）。打っている間のダブルクリックは、矢印を caret に戻して中身から打ち直す。
fn Edit::start(self : Edit, keep~ : Bool, ready~ : Bool) -> Edit? {
  let wait = keep && !ready
  match self {
    Checking | Typing({ checking: true, .. }) => None
    Idle => Some(Typing(Typing::new(Cell(arrows=Caret), waiting=wait)))
    Typing(t) =>
      Some(
        Typing({ ..t, place: Cell(arrows=Caret), waiting: t.waiting || wait, }),
      )
  }
}

///|
/// editor か数式バー（from_bar）の文字が text に変わった。編集していなければ、打った文字から始める。
/// セルに打つのは中身を置き換え、数式バーに打つのは中身を直す（届いていなければ、届いた中身の後ろへ足すので待つ）。
/// 打った文字で、差し込んでいた参照は終わり、Esc で閉じた候補はまた出す。確かめている間は Checking のまま（外は文字を捨てる）。
fn Edit::typed(
  self : Edit,
  from_bar~ : Bool,
  ready~ : Bool,
  text~ : String,
) -> Edit {
  match self {
    Checking => Checking
    Idle =>
      Typing(
        Typing::new(
          if from_bar {
            Bar
          } else {
            Cell(arrows=Point)
          },
          waiting=from_bar && !ready,
        ),
      )
    Typing(t) =>
      Typing({
        ..t.text_changed(text),
        point: None,
        suggest: if t.suggest is Hidden {
          Off
        } else {
          t.suggest
        },
      })
  }
}

///|
/// 打つ先の中身が届いた。待っていた編集なら待つのをやめ、届いた中身を前へ足す欄（打っていた所）を返す。
fn Edit::arrived(self : Edit) -> (Edit, EditPlace?) {
  match self {
    Typing(t) if t.waiting => (Typing({ ..t, waiting: false, }), Some(t.place))
    _ => (self, None)
  }
}

///|
/// シート sheet のセル at に、打った文字 text を確定する。needs_check は書く前に規則を確かめるか（CellLoad::needs_check）。
/// 次の状態は、待つならそのまま、確かめるか別の確定の確かめを待っているなら Checking、書くなら Idle。
fn Edit::commit(
  self : Edit,
  needs_check~ : Bool,
  sheet~ : String,
  at~ : @core.CellRef,
  text~ : String,
) -> (Edit, CommitStep) {
  let clash = match self {
    Typing({ waiting: true, .. }) => return (self, Wait)
    Typing({ clash: Some(c), .. }) if c.sheet == sheet && c.at == at =>
      Some({ clash: c, typed: text, })
    _ => None
  }
  // 別の確定の確かめをまだ待っていれば、書いても Checking に戻る（返事までは新しく編集を始めない）
  let waiting_check = self is Typing({ checking: true, .. })
  if needs_check {
    (Checking, Check(clash))
  } else if waiting_check {
    (Checking, Send(clash))
  } else {
    (Idle, Send(clash))
  }
}

///|
/// 確かめの返事か、断りの dialog の答えが出た。確かめ終えて Idle にする。確かめを待ちながら打っていれば、その印を下ろす。
fn Edit::answered(self : Edit) -> Edit {
  match self {
    Checking => Idle
    Typing({ checking: true, .. } as t) => Typing({ ..t, checking: false, })
    _ => self
  }
}

///|
/// 確定したセルの編集に、打った文字のまま戻る（断りの Retry、衝突の確定の断り）。打っている間の衝突 clash も戻す。
/// 戻った編集の矢印は caret を動かす。ほかのセルで打ち始めていたら、その編集を奪わない（None）。
/// 確かめている間でも戻る（別の確定の衝突の断りが届いた）。待っている確かめは Typing.checking で持ち越す。
/// same_sheet は、確定したセルのシートを今も開いているか。別のシートへ移っていたら戻らない（None）。
fn Edit::reopen(
  self : Edit,
  clash~ : EditClash? = None,
  same_sheet~ : Bool,
) -> Edit? {
  guard same_sheet else { return None }
  match self {
    Typing(_) => None
    Idle => Some(Typing(Typing::new(Cell(arrows=Caret), clash~)))
    // 待っている確かめは、戻った編集が持ち越す（返事までは、この編集を終えても新しく始めない）
    Checking =>
      Some(Typing(Typing::new(Cell(arrows=Caret), clash~, checking=true)))
  }
}

///|
/// 編集をやめた（Esc、確定、打つ先の行か列が消えた）。確かめを待ちながら打っていれば、確かめに戻る。
fn Edit::ended(self : Edit) -> Edit {
  match self {
    Typing({ checking: true, .. }) => Checking
    Typing(_) => Idle
    _ => self
  }
}

///|
/// シートを開き直した。打っていた編集は捨てる（残すと、届いた中身と打った文字を、開いたシートのセルの編集として
/// 受けてしまう）。確かめを待ちながら打っていた編集は、捨てて Checking に戻る（ended と同じ）。確かめている間は残す（返事が来るまで編集を始めない決まりは、シートを移っても同じ）。
fn Edit::sheet_opened(self : Edit) -> Edit {
  self.ended()
}

///|
/// 式に参照 point を差し込んだ（None は、F4 で `$` を回して差し込みを終えた）。
fn Typing::pointed(self : Typing, point : PointEdit?) -> Typing {
  { ..self, point, }
}

///|
/// 格子を押して参照を差し込み、ボタンを押した（held が真）か、離した。押したままのドラッグは差し込んだ範囲を広げる。
fn Typing::pressed(self : Typing, held : Bool) -> Typing {
  { ..self, held, }
}

///|
/// 候補の面を view にした（作り直し、↑↓、Esc）。
fn Typing::suggested(self : Typing, view : SuggestView) -> Typing {
  { ..self, suggest: view, }
}

///|
/// 候補を確定した。打っている語を名前に置き換えたので、候補を閉じ、差し込みを終える。
fn Typing::accepted(self : Typing) -> Typing {
  { ..self, suggest: Off, point: None, }
}

///|
/// 打っている文が text に変わった（打つ、参照の差し込み、F4、候補の確定）。衝突の札が出た後に変えたら、札を見たことにする。
fn Typing::text_changed(self : Typing, text : String) -> Typing {
  { ..self, clash: self.clash.map(c => c.on_input(text)), }
}

///|
/// ほかの書き手の change で、打っているセルの衝突が clash になった。
fn Typing::clashed(self : Typing, clash : EditClash?) -> Typing {
  { ..self, clash, }
}

///|
/// 編集しているか。
fn App::is_editing(self : App) -> Bool {
  self.edit is Typing(_)
}

///|
/// 打っている間なら、出来事の関数 f で打っている状態を置き換える。編集していなければ何もしない。
fn App::update_typing(self : App, f : (Typing) -> Typing) -> Unit {
  if self.edit is Typing(t) {
    self.edit = Typing(f(t))
  }
}

///|
/// 打っている間の状態。編集していなければ None。
fn App::typing(self : App) -> Typing? {
  match self.edit {
    Typing(t) => Some(t)
    _ => None
  }
}
