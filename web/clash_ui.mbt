///|
/// 打っている間の衝突。人がセルを打っている間に、ほかの書き手（CLI かほかの画面）が同じセルを書いたら、数式バーの右の端に
/// 札（#clash）を重ねる。確定は、打ち始めたときの中身を expect に付けて送るので、サーバーは今の中身と違えば書かずに skipped で断る
/// （後の書き込みが勝つ決まりは変えず、黙って上書きしないことだけを足す）。断られたら打った文のまま編集に戻り、
/// 次の確定は届いた今の中身を expect にする（人が今の中身を見たうえで上書きする）。

///|
/// 変更 change のうち、シート sheet の値を書いたセルの（番地, 書く前, 書いた後）。値の書き込みの written と、値の直し
/// （直す前の中身が分かるものだけ）。
fn wrote_cells(
  change : @view.Change,
  sheet : String,
) -> Array[(@core.CellRef, @view.Entry, @view.Entry)] {
  match (change, change.cell_values()) {
    (_, Some(r)) if r.sheet == sheet =>
      r.written.map(w => (w.at, w.before, w.after))
    (Fix(r), _) =>
      r.fixed.filter_map(f => {
        match f.change {
          Value(before=Some(before), after~) if f.sheet == sheet &&
            f.at is Cell(at) => Some((at, before, after))
          _ => None
        }
      })
    _ => []
  }
}

///|
/// 打っている (sheet, at) に、版を上げた event e が届いた後の衝突。e がほかの書き手の書き込みで、打っているセルの値を
/// 書いていれば（wrote_cells）、衝突にし、札が新しく出たので Unseen にする（人が見ていた中身は、前の衝突の確定の expect か、
/// 初めてなら書く前の中身）。それ以外は prev のまま。own は自分の client、typed は届いたときに打っている文。
fn clash_of_event(
  prev : EditClash?,
  sheet : String,
  at : @core.CellRef,
  e : @view.ChangeEvent,
  own : String,
  typed : String,
) -> EditClash? {
  guard author_of(e.client, own) is Some(author) else { return prev }
  for w in wrote_cells(e.change, sheet) {
    guard w.0 == at else { continue }
    let seen_before = match prev {
      Some(p) if p.sheet == sheet && p.at == at => p.commit_expect()
      _ => w.1
    }
    return Some({
      sheet,
      at,
      author,
      now: w.2,
      seen: Unseen(seen_before, typed),
    })
  }
  prev
}

///|
/// 人の操作（参照の差し込み、F4 の `$`、関数の候補の確定）で、打っている文を text にし caret を置く。input のイベントは
/// 出ないので、衝突の札を見たかもここで決める（ほかの書き手の変更に合わせた書き換えは、これを通さない）。
fn put_typed(app : App, text : String, caret : Int32) -> Unit {
  set_input_text_caret(text, caret)
  app.update_typing(t => t.text_changed(text))
}

///|
/// 確定の返事 reply で、セル at が「ほかで変わった」で断られていれば、その今の中身。書けたか、ほかの理由なら None。
fn clash_refused(reply : Json, at : @core.CellRef) -> @view.Entry? {
  // 読めない返事は衝突と見なさない（送った値は帯の skipped_text が読めなかったと言う）
  guard @view.SetReply::of_json(reply) is Ok({ skipped: list, .. }) else {
    return None
  }
  list
  .search_by(k => k.at == at && k.why is (Changed | StyleChanged(..)))
  .map(i => list[i].now)
}

///|
/// 札の文。人が選べる操作で書く。今の中身は長ければ切る（札は数式バーの右の端の 1 行に収める）。
fn clash_text(c : EditClash) -> String {
  clash_sentence(c.author, clash_value_text(entry_shown(c.now)))
}

///|
/// 札の全文（title）。今の中身を切らない。札の 1 行に収まらず切れた文の残りを、ポインタを載せて読む。
fn clash_full_text(c : EditClash) -> String {
  clash_sentence(c.author, entry_shown(c.now))
}

///|
/// 札を出す（None なら隠す）。札の文は切った中身で、title に全文を入れる。
fn show_clash(clash : EditClash?) -> Unit {
  match clash {
    Some(c) => set_clash(clash_text(c), clash_full_text(c))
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
// FIXME: 拾うのは値の書き込みと値の直し（wrote_cells）だけ。ほかの書き手の範囲の移動、並べ替え、セルの挿入と削除で
// 打っているセルの中身が替わっても札は出ず、確定はその中身を上書きする
fn clash_on_change(app : App, e : @view.ChangeEvent) -> Unit {
  guard app.typing() is Some(t) && app.sheet is Some(sv) else { return }
  let next = clash_of_event(
    t.clash,
    sv.name,
    app.sel.cursor,
    e,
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
