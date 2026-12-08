///|
/// 帯の吹き出しに出す知らせ（サーバーとのつながり、読み込みの失敗、操作の断り、選ぶ操作の断り）。
/// 4 つは別々に立ち、同時に出る（優先の順は無く、帯の文は text の順につなぐ）。それぞれ決まった出来事でだけ消える。
/// 不変で、出来事の関数が返した値で置き換える（App::notify）。帯へは描画の予約の中で写す（render_notices）ので、
/// 知らせを変えた所で帯を書き直さなくてよい。

///|
/// サーバーとのつながり（SSE）。初めてつなぐ前も Connected（帯に何も出さない）。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Link {
  Connected
  Lost
}

///|
/// つなぎ直したときに、切れていたか。
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum Rejoin {
  /// 初めてつないだか、切れていなかった。取り直さない
  Stayed
  /// 切れていた。形、版、コメント、タブを取り直す
  Resumed
}

///|
// Eq は App::notify が変わったかを比べるのに使う。Debug はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct Notices {
  link : Link
  /// シートの形と塊を読めなかった。形が読めるか、つなぎ直すまで残す
  load : String?
  /// 操作（書き込み）の断りと、戻さなかったセル。次の書き込みが通るか、吹き出しを閉じるまで残す
  refusal : String?
  /// 選ぶ操作の断り（リンク、格子の端へ寄せた、⌘矢印の端）。選び直すか、吹き出しを閉じるまで残す
  selecting : String?
}

///|
fn Notices::new() -> Notices {
  { link: Connected, load: None, refusal: None, selecting: None, }
}

///|
/// サーバーとのつながりが切れた。
fn Notices::lost(self : Notices) -> Notices {
  { ..self, link: Lost, }
}

///|
/// つながった。切れていたなら、切れている間の読み込みの失敗も消し、取り直すよう返す。
fn Notices::rejoined(self : Notices) -> (Notices, Rejoin) {
  match self.link {
    Lost => ({ ..self, link: Connected, load: None, }, Resumed)
    Connected => (self, Stayed)
  }
}

///|
/// シートの形か塊を読めなかった。
fn Notices::load_failed(self : Notices, text : String) -> Notices {
  { ..self, load: said(Some(text)), }
}

///|
/// シートの形が読めた。
fn Notices::loaded(self : Notices) -> Notices {
  { ..self, load: None, }
}

///|
/// 操作を断った（送る前に断ったか、書き込みが通らなかった）。
fn Notices::refused(self : Notices, text : String) -> Notices {
  self.outcome(Some(text))
}

///|
/// 操作の結果。refusal が None なら通ったので、前の断りを消す。
fn Notices::outcome(self : Notices, refusal : String?) -> Notices {
  { ..self, refusal: said(refusal), }
}

///|
/// 書き込みの返事の状態 status。2xx なら操作が通ったので、前の操作の断りを消す（どの操作が通っても消す）。
/// 読み込みとつながりの失敗、選ぶ操作の断りは残す。
fn Notices::replied(self : Notices, status : Int32) -> Notices {
  if status >= 200 && status < 300 {
    self.outcome(None)
  } else {
    self
  }
}

///|
/// 空の文は「無し」として持つ（帯に空白だけを足さない）。知らせを作る所はどれもここを通す。
fn said(text : String?) -> String? {
  text.filter(t => t != "")
}

///|
/// 帯に出す知らせを、空でないものだけ「。」でつなぐ。どれも無いか空なら None。
/// 書いた側が足す知らせ（捨てた歩、入力規則を確かめられなかったこと）を先に、返事が決める知らせを後に並べる。
fn join_notes(notes : Array[String?]) -> String? {
  said(Some(notes.filter_map(said).join("。")))
}

///|
/// 選ぶ操作を断った。
fn Notices::move_refused(self : Notices, text : String) -> Notices {
  { ..self, selecting: said(Some(text)), }
}

///|
/// 人の操作で選び直した。前の選ぶ操作の断りを消す。
fn Notices::moved(self : Notices) -> Notices {
  { ..self, selecting: None, }
}

///|
/// 吹き出しを閉じた。操作の断りと選ぶ操作の断りは消す。つながりと読み込みの失敗は、直るまで状態として残す。
fn Notices::closed(self : Notices) -> Notices {
  { ..self, refusal: None, selecting: None, }
}

///|
/// サーバーとつながっているか。
fn Notices::connected(self : Notices) -> Bool {
  self.link is Connected
}

///|
/// 帯の文。つながり、読み込み、操作、選ぶ操作の順に空白でつなぐ。何も無ければ空。
fn Notices::text(self : Notices) -> String {
  let link = match self.link {
    Lost =>
      Some(
        "サーバーとつながっていない。xcel-serve を起動し直すと、自動でつなぎ直す",
      )
    Connected => None
  }
  [link, self.load, self.refusal, self.selecting].filter_map(t => t).join(" ")
}
