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
  /// 確定で expect に付ける中身。最初は打ち始めたときの中身（最初に届いた written の before）、断られた後は断りの now
  expect : @view.Entry
  /// 届いた今の中身（最後に届いた written の after か、断りの now）
  now : @view.Entry
}

///|
/// 打っている (sheet, at) に、change の event の data が届いた後の衝突。data がほかの書き手の書き込みで、written に
/// 打っているセルがあれば、衝突にする（前から衝突なら expect は前のまま、now と書き手は届いたものにする）。
/// それ以外は prev のまま。own は自分の client。
fn EditClash::of_event(
  prev : EditClash?,
  sheet : String,
  at : @core.CellRef,
  data : Json,
  own : String,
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
    let expect = match prev {
      Some(p) if p.sheet == sheet && p.at == at => p.expect
      _ => before
    }
    return Some({ sheet, at, author, expect, now, })
  }
  prev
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
/// 断られた後の衝突。次の確定は、今の中身を expect にして上書きする。
fn EditClash::refused(self : EditClash, now : @view.Entry) -> EditClash {
  { ..self, expect: now, now, }
}

///|
/// 数式バーの右の端の札の文。
fn EditClash::text(self : EditClash) -> String {
  let now = entry_text(self.now.to_json())
  if self.expect == self.now {
    "今は \{now}。もう一度確定すると上書きする"
  } else {
    "打っている間に\{self.author.label()}書き換えた（今は \{now}）。確定すると、上書きせずに知らせる"
  }
}

///|
/// 打った中身 input を (sheet, at) に書く本文。expect があれば、今の中身が expect のときだけ書く。
fn entry_body(
  sheet : String,
  at : @core.CellRef,
  input : @view.Input,
  client : String,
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
    client,
    base: Some(base),
    undoes: None,
  }
}

///|
/// 打っている間に change が届いた。打っているセルが書かれていれば、札を出す。
// FIXME: 拾うのは値の書き込み（event: change の written）だけ。ほかの書き手の範囲の移動、並べ替え、セルの挿入と削除で
// 打っているセルの中身が替わっても札は出ず、確定はその中身を上書きする
fn clash_on_change(app : App, data : Json) -> Unit {
  guard app.editing && app.sheet is Some(sv) else { return }
  let next = EditClash::of_event(
    app.clash,
    sv.name,
    app.cursor(),
    data,
    app.client,
  )
  if next != app.clash {
    app.clash = next
    show_clash(next.map(c => c.text()).unwrap_or(""))
  }
}

///|
/// 衝突の札を消す（編集を終えたとき）。打っている間は届いた change で打つ先の中身を取り直さない（main.mbt）ので、
/// 衝突があれば、ほかの書き手が書いた今の中身を取り直す。取り直さないと、Esc の後の数式バーと F2 が古い中身のままで、
/// 次の確定が expect 無しに上書きする。
fn clear_clash(app : App) -> Unit {
  if app.clash is Some(_) {
    app.clash = None
    show_clash("")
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
  guard !app.editing && resume_edit(app, clash.sheet, clash.at, typed) else {
    return false
  }
  let next = clash.refused(now)
  app.clash = Some(next)
  show_clash(next.text())
  true
}

///|
/// 衝突のあるセルの確定。typed は打った文（断られたら、この文のまま編集に戻る）。
priv struct ClashCommit {
  clash : EditClash
  typed : String
}
