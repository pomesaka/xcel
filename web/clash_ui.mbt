///|
/// 打っている間の衝突。人がセルを打っている間に、ほかの書き手（CLI かほかの画面）が同じセルを書いたら、数式バーの右の端に
/// 札（#clash）を重ねる。確定は、打ち始めたときの中身を expect に付けて送るので、サーバーは今の中身と違えば書かずに skipped で断る
/// （後の書き込みが勝つ決まりは変えず、黙って上書きしないことだけを足す）。断られたら打った文のまま編集に戻り、
/// 次の確定は届いた今の中身を expect にする（人が今の中身を見たうえで上書きする）。

///|
/// 打っているセルを、ほかの書き手が書いたこと。
// Debug はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct EditClash {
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
// Debug はテストの assert_eq だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum ClashSeen {
  /// 札が出てから、打っている文が札の出たときの文（2 つ目）のまま。確定はこの中身（札が出る前に人が見ていた中身）を
  /// expect に付けて送り、今の中身と違うのでサーバーが断る
  Unseen(@view.Entry, String)
  /// 札が出てから打っている文を変えたか、1 回断られた。確定は今の中身（now）を expect に付けて上書きする
  Seen
}

///|
/// 打っている (sheet, at) に、change の event の data が届いた後の衝突。data がほかの書き手の書き込みで、written に
/// 打っているセルがあれば、衝突にし、札が新しく出たので Unseen にする（人が見ていた中身は、前の衝突の確定の expect か、
/// 初めてなら written の before）。それ以外は prev のまま。own は自分の client、typed は届いたときに打っている文。
fn EditClash::of_event(
  prev : EditClash?,
  sheet : String,
  at : @core.CellRef,
  data : Json,
  own : String,
  typed : String,
) -> EditClash? {
  guard str(field(data, "sheet")) is Some(s) &&
    s == sheet &&
    author_of(str(field(data, "client")).unwrap_or(""), own) is Some(author) &&
    field(data, "written") is Some(Array(list)) else {
    return prev
  }
  for w in list {
    guard str(field(w, "at")).bind(a => @core.CellRef::parse(a)) is Some(a) &&
      a == at &&
      field(w, "before").map(@view.entry_of_json) is Some(Ok(before)) &&
      field(w, "after").map(@view.entry_of_json) is Some(Ok(now)) else {
      continue
    }
    let seen_before = match prev {
      Some(p) if p.sheet == sheet && p.at == at => p.commit_expect()
      _ => before
    }
    return Some({ sheet, at, author, now, seen: Unseen(seen_before, typed), })
  }
  prev
}

///|
/// 入力欄の input のイベントの後の衝突。打っている文 typed が札の出たときの文と違えば、見たことにする。
/// IME の確定は文が同じでも input を出すので、イベントでなく文を比べる。
fn EditClash::on_input(self : EditClash, typed : String) -> EditClash {
  match self.seen {
    Unseen(_, shown) if shown != typed => { ..self, seen: Seen, }
    _ => self
  }
}

///|
/// 人の操作（参照の差し込み、F4 の `$`、関数の候補の確定）で、打っている文を text にし caret を置く。input のイベントは
/// 出ないので、衝突の札を見たかもここで決める（ほかの書き手の変更に合わせた書き換えは、これを通さない）。
fn put_typed(app : App, text : String, caret : Int32) -> Unit {
  set_input_text_caret(text, caret)
  app.update_typing(t => t.text_changed(text))
}

///|
/// 確定で expect に付ける中身。
fn EditClash::commit_expect(self : EditClash) -> @view.Entry {
  match self.seen {
    Unseen(e, _) => e
    Seen => self.now
  }
}

///|
/// 確定の返事 reply で、セル at が「ほかで変わった」で断られていれば、その今の中身。書けたか、ほかの理由なら None。
fn clash_refused(reply : Json, at : @core.CellRef) -> @view.Entry? {
  guard field(reply, "skipped") is Some(Array(list)) else { return None }
  for s in list {
    if str(field(s, "why")) == Some("changed") &&
      str(field(s, "at")).bind(a => @core.CellRef::parse(a)) == Some(at) &&
      field(s, "now").map(@view.entry_of_json) is Some(Ok(now)) {
      return Some(now)
    }
  }
  None
}

///|
/// 断られた後の衝突。断りで人は札を見たので、次の確定は今の中身を expect にして上書きする。
fn EditClash::refused(self : EditClash, now : @view.Entry) -> EditClash {
  { ..self, now, seen: Seen, }
}

///|
/// 札の文。人が選べる操作で書く。今の中身は長ければ切る（札は数式バーの右の端の 1 行に収める）。
fn EditClash::text(self : EditClash) -> String {
  clash_sentence(self.author, clash_value_text(entry_text(self.now.to_json())))
}

///|
/// 札の全文（title）。今の中身を切らない。札の 1 行に収まらず切れた文の残りを、ポインタを載せて読む。
fn EditClash::full_text(self : EditClash) -> String {
  clash_sentence(self.author, entry_text(self.now.to_json()))
}

///|
/// 札を出す（None なら隠す）。札の文は切った中身で、title に全文を入れる。
fn show_clash(clash : EditClash?) -> Unit {
  match clash {
    Some(c) => set_clash(c.text(), c.full_text())
    None => set_clash("", "")
  }
}

///|
fn clash_sentence(author : Author, now : String) -> String {
  "\{author.label()}このセルを \{now} にした。Esc で \{now} を残す、Enter で上書き"
}

///|
/// 札に出す今の中身。clash_value_max 文字より長ければ切って … を付ける。
fn clash_value_text(text : String) -> String {
  let chars = text.to_array()
  if chars.length() <= clash_value_max {
    text
  } else {
    String::from_array(chars[:clash_value_max - 1].to_owned()) + "…"
  }
}

///|
let clash_value_max : Int32 = 16

///|
/// 打った中身 input を (sheet, at) に書く本文。expect があれば、今の中身が expect のときだけ書く。
fn entry_body(
  sheet : String,
  at : @core.CellRef,
  input : @view.Input,
  base : Int32,
  expect : @view.Entry?,
) -> @view.SetBody {
  {
    sheet,
    cells: [
      {
        at,
        entry: input.entry,
        expect,
        style: input.num_fmt.map(n => @view.StyleWrite::Typed(n)),
        kind: None,
      },
    ],
    base: Some(base),
    undoes: None,
  }
}

///|
/// 打っている間に change が届いた。打っているセルが書かれていれば、札を出す。
// FIXME: 拾うのは値の書き込み（event: change の written）だけ。ほかの書き手の範囲の移動、並べ替え、セルの挿入と削除で
// 打っているセルの中身が替わっても札は出ず、確定はその中身を上書きする
fn clash_on_change(app : App, data : Json) -> Unit {
  guard app.typing() is Some(t) && app.sheet is Some(sv) else { return }
  let next = EditClash::of_event(
    t.clash,
    sv.name,
    app.sel.cursor,
    data,
    app.client,
    input_text_now(),
  )
  if next != t.clash {
    app.update_typing(t => t.clashed(next))
    show_clash(next)
  }
}

///|
/// 衝突の札を消す（編集を終えたとき。clash は終えた編集が持っていた衝突）。打っている間は届いた change で打つ先の中身を
/// 取り直さない（main.mbt）ので、衝突があれば、ほかの書き手が書いた今の中身を取り直す。取り直さないと、Esc の後の数式バーと
/// F2 が古い中身のままで、次の確定が expect 無しに上書きする。
fn clear_clash(app : App, clash : EditClash?) -> Unit {
  if clash is Some(_) {
    show_clash(None)
    load_input(app)
  }
}

///|
/// 衝突のあるセルの確定が断られた。打った文 typed のまま、そのセルの編集に戻り、札を今の中身に直す。戻れたら true。
fn clash_refused_back(
  app : App,
  clash : EditClash,
  now : @view.Entry,
  typed : String,
) -> Bool {
  // 確定の後にほかのセルで打ち始めていたら、その編集を奪わない（帯の断りの文だけが残る）
  let next = clash.refused(now)
  guard resume_edit(app, clash.sheet, clash.at, typed, clash=Some(next)) else {
    return false
  }
  show_clash(Some(next))
  true
}

///|
/// 衝突のあるセルの確定。typed は打った文（断られたら、この文のまま編集に戻る）。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct ClashCommit {
  clash : EditClash
  typed : String
}
