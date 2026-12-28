///|
/// 人がセルや範囲に付けたコメントと、そこでの人と Claude のやりとり。
/// コメントは xlsx に書かず、ブックの横の別のファイルに置く（置き場はサーバーが決める）。
/// 取引先へ渡す xlsx に、Claude とのやりとりを残さないためだ。
/// ここはファイルにも時計にも触れない。時刻は呼ぶ側が文字で渡す。

///|
/// やりとりの 1 件。人の文か Claude の返事。at は手元の時刻の ISO 8601（`2026-12-05T21:03:00+09:00`）。
/// 変えた範囲（changed）は Claude の返事だけが持つ。人の文は頼みで、セルを変えたのは Claude なので、型で分ける。
#derive(Eq, Debug)
pub(all) enum Message {
  Human(at~ : String, text~ : String)
  /// changed は、Claude がこの返事を書くまでにブックで変えた範囲（無ければ空）。画面は押すとそこへ移る片にする
  Claude(at~ : String, text~ : String, changed~ : Array[ChangedRange])
}

///|
pub fn Message::at(self : Message) -> String {
  match self {
    Human(at~, ..) | Claude(at~, ..) => at
  }
}

///|
pub fn Message::text(self : Message) -> String {
  match self {
    Human(text~, ..) | Claude(text~, ..) => text
  }
}

///|
/// Claude の返事が変えた範囲の 1 つ。sheet は今のブックのシートの名前で、コメントのシートと違ってよい。
/// コメントの範囲と同じく、ブックの編集でずらし（Comments の shift）、ファイルにはディスクの xlsx の名前と番地で書く（place）。
#derive(Eq, Debug)
pub struct ChangedRange {
  sheet : String
  range : @core.Range
  priv place : FilePlace
}

///|
/// 返事を書くときに Claude が渡した範囲。ディスクの番地は、保存していない編集を逆にたどって決める（FilePlace の Added）。
pub fn ChangedRange::new(sheet : String, range : @core.Range) -> ChangedRange {
  { sheet, range, place: Added, }
}

///|
/// 1 つのコメント。range はシートの上のセルか範囲。thread は書いた順で、足すだけで消さない。
/// unsent は、人が送ったのに届け先（チャネル）が無かった印。送り直すか、Claude が返事を書くと外れる。
/// resolved と unsent は別々に立つ。どの組み合わせが誰の番かは Comment::turn が決める。
/// unsent が立つのは最後が人の文のときだけ（asking。Comments::record_delivery と from_json が守り、Claude の返事が外す）。
/// 外からは読むだけにし、変えるのは Comments の add、say、set_resolved、record_delivery を通す（決まりをそこに置くため）。
/// sheet と range は今のブックの名前と A1 の番地で持ち、行と列の挿入と削除では Comments::edit_lines でずらし、
/// シートの名前の変更では Comments::edit_sheet で付け替える。
/// ファイルに書く名前と番地は place が持つ（保存していない編集では変わらない）。
#derive(Eq, Debug)
pub struct Comment {
  id : String
  sheet : String
  range : @core.Range
  thread : Array[Message]
  mut resolved : Bool
  mut unsent : Bool
  /// 保存していない挿入の行にだけあったまま、サーバーが止まったコメント。ファイルには挿入の直前の行に寄せて
  /// 書いたので、人が付けた行とずれているかもしれない（Comments::to_file_json）。一度立ったら下ろさない
  snapped : Bool
  /// ディスクの xlsx のシートの名前と番地での置き場。ファイルに書く名前と番地
  priv mut place : FilePlace
}

///|
/// コメントの、ディスクの xlsx（最後に保存したブック）のシートの名前と番地での置き場。
/// 守る決まりは「ファイルの名前と番地は、いつもディスクの xlsx と合う」。
/// WHY 今の範囲から逆に求めない: 保存していない削除で縮んだか消えた範囲は、逆に当てても元の広さに戻らない
#derive(Eq, Debug)
priv enum FilePlace {
  /// 保存したブックのシートの名前と番地。保存していない行と列の編集とシートの名前の変更では変わらない。
  /// 保存したら今の名前と範囲に揃える
  OnDisk(String, @core.Range)
  /// 最後の保存の後に足したコメント。ディスクの名前と番地を持たないので、保存していない編集を今の名前と範囲に
  /// 逆に当てて書く（place_on_disk）
  Added
}

///|
/// ブックの編集 1 つで、コメントがどうなったか。
#derive(Eq, Debug)
pub struct CommentShift {
  /// 範囲が全部消えて外したコメントの id（行と列とシートの編集の返事の comments_removed）
  removed : Array[String]
  /// コメントの範囲か返事の変えた範囲の動いたコメントの id（移動と並べ替えの返事の comments_moved）
  moved : Array[String]
}

///|
/// コメントのやりとりが、いま誰の番か。resolved、unsent、最後の文から Comment::turn が導く。画面の状態もこれから決める。
#derive(Eq, Debug)
pub(all) enum Turn {
  /// 人が解決にした。届いていなかった頼みも、解決が勝つ
  Resolved
  /// 人の文が Claude に届いていて、返事を待っている
  Waiting
  /// 人の文に届け先（チャネル）が無かった。チャネルがつながると送り直す
  Undelivered
  /// 最後が Claude の返事
  Answered
}

///|
/// いま誰の番か。解決していれば Resolved。でなければ、最後が人の文なら、届いていないとき Undelivered、届いたとき
/// Waiting。最後が Claude の返事なら Answered。
pub fn Comment::turn(self : Comment) -> Turn {
  if self.resolved {
    return Resolved
  }
  match self.thread.last() {
    Some(Human(..)) => if self.unsent { Undelivered } else { Waiting }
    Some(Claude(..)) => Answered
    // add も from_json も人の文から作るので、空のやりとりは無い
    None => Answered
  }
}

///|
/// Claude の返事を待っているか（Comment::turn が Waiting）。
pub fn Comment::waiting(self : Comment) -> Bool {
  self.turn() is Waiting
}

///|
/// ブックに付いたコメントの全部。
#derive(Eq, Debug)
pub struct Comments {
  items : Array[Comment]
  /// 保存していない行か列かシートの削除で範囲が全部消えたコメント。ディスクの xlsx にはまだその行か列があるので、
  /// 保存するまではファイルに残す（起動し直すとディスクの番地で戻る）。画面と API には出さない
  priv gone : Array[Comment]
  /// 保存していない行か列かシートの削除で消えた、返事の変えた範囲のうち、ディスクの番地を持つもの。gone と同じく、
  /// 保存するまではファイルの元の位置に書く。画面と API には出さない。1 回の削除で消えたものを 1 つの組にし、
  /// 削除の順に並べる（組の中の位置は、その削除の前の並びで数える）
  priv gone_changed : Array[Array[(ChangedAt, ChangedRange)]]
  /// 次に振る id の番号。守る決まりは「id の番号は、消したものも含めて二度と使わない」。
  /// WHY 残っているコメントから数えない: 消えたコメントの id をチャネルの知らせで覚えたエージェントが、
  /// 同じ id で新しいコメントへ返事を書いてしまう。初めの値は Comments::parse が決め、その後に上げるのは
  /// Comments::add だけで、下げない
  priv mut next : Int32
}

///|
/// コメントの読み書きの誤り。
pub(all) suberror CommentError {
  CommentError(String)
}

///|
/// ブックの編集で、コメントの範囲か返事の変えた範囲（シートの名前, 範囲）がどうなるか。
/// コメントの範囲と変えた範囲を同じ決まりでずらすため、編集ごとの決まりは lines_shift、sheet_shift、move_shift、
/// sort_shift の 1 つだけに置き、Comments::shift が両方に当てる。
priv enum Shifted {
  /// 変わらない
  Kept
  /// 移った（シートの名前が変わることもある）
  To(String, @core.Range)
  /// 範囲が全部消えた
  Gone
}

///|
/// シート sheet の行か列の編集。範囲が全部消えたら Gone。sheet は大文字小文字を区別しない。
fn lines_shift(
  sheet : String,
  edit : @core.LineEdit,
) -> (String, @core.Range) -> Shifted {
  let lower = @core.name_key(sheet)
  fn(s, r) {
    if @core.name_key(s) != lower {
      return Kept
    }
    match edit.range(r) {
      Some(after) => if after == r { Kept } else { To(s, after) }
      None => Gone
    }
  }
}

///|
/// シートの名前の変更と削除。名前を変えたシートの範囲は新しい名前にし、消したシートの範囲は Gone。
/// シートを足すか移しても何も変わらない。シートの名前は大文字小文字を区別しない。
fn sheet_shift(edit : @core.SheetEdit) -> (String, @core.Range) -> Shifted {
  fn(s, r) {
    match @core.sheet_after(s, edit) {
      // 綴りだけが変わった名前の変更も新しい綴りにする
      Named(to) => if to == s { Kept } else { To(to, r) }
      Gone => Gone
    }
  }
}

///|
/// 範囲の移動（Excel の切り取りと貼り付け）。全部が元の範囲の中にある範囲を先へ動かす。一部だけ重なる範囲と、
/// 先の範囲で上書きされたセルの範囲は変えない（コメントは人と Claude のやりとりなので、セルの中身と一緒に消さない）。
fn move_shift(mv : @core.RangeMove) -> (String, @core.Range) -> Shifted {
  fn(s, r) {
    match mv.moved_range(s, r) {
      Some(to) => To(mv.to_sheet, to)
      None => Kept
    }
  }
}

///|
/// 行の並べ替え。1 つの行の中にあり、列が並べる範囲の中の範囲を、行と一緒に動かす。いくつもの行に掛かる範囲と、
/// 列が範囲をはみ出す範囲は動かさない（どの行についていくか決まらない）。
fn sort_shift(order : @core.RowOrder) -> (String, @core.Range) -> Shifted {
  fn(s, r) {
    guard r.start.row == r.end.row &&
      order.range.contains(r.start) &&
      order.range.contains(r.end) else {
      return Kept
    }
    match order.moved(s, r.start) {
      Some(to) => To(s, { start: to, end: { ..r.end, row: to.row, }, })
      None => Kept
    }
  }
}

///|
/// 変えた範囲の並びに shift を当てる。消えた範囲は落とす。どれも変わらなければ None（同じ配列を使い続ける）。
fn shift_changed(
  changed : Array[ChangedRange],
  shift : (String, @core.Range) -> Shifted,
) -> Array[ChangedRange]? {
  let mut touched = false
  let out = []
  for x in changed {
    match shift(x.sheet, x.range) {
      Kept => out.push(x)
      To(sheet, range) => {
        touched = true
        out.push({ ..x, sheet, range, })
      }
      Gone => touched = true
    }
  }
  if touched {
    Some(out)
  } else {
    None
  }
}

///|
/// 編集の決まり shift を、コメントの範囲と、全部のコメントの返事の変えた範囲に当てる。範囲が全部消えたコメントは
/// やりとりごと外す（Excel も、消した行のメモを消す）。外したコメントのうちディスクの番地を持つものは、保存するまで
/// ファイルに残す（gone）。返すのは（外したコメントの id, コメントの範囲か返事の変えた範囲の動いたコメントの id）。
/// 1 つ目は行と列とシートの編集の返事の comments_removed に、2 つ目は移動と並べ替えの comments_moved になる。
/// 変えた範囲だけが動いたコメントも 2 つ目に入れる（画面はその id があればコメントを読み直す）。
/// ファイルに書く置き場（place）は変えない。ディスクの xlsx では、保存するまで中身は元の番地にある。
/// 消えた返事の変えた範囲のうちディスクの番地を持つものも、同じく保存するまでファイルに残す（gone_changed）。
fn Comments::shift(
  self : Comments,
  shift : (String, @core.Range) -> Shifted,
) -> (Array[String], Array[String]) {
  let removed = []
  let moved = []
  let kept = []
  let gone_changed = []
  for c in self.items {
    let mut touched = false
    for i, m in c.thread {
      if m is Claude(changed~, ..) {
        for j, x in changed {
          if x.place is OnDisk(_, _) && shift(x.sheet, x.range) is Gone {
            gone_changed.push(({ id: c.id, message: i, index: j, }, x))
          }
        }
      }
      if m is Claude(at~, text~, changed~) &&
        shift_changed(changed, shift) is Some(changed) {
        // やりとりの配列を書き換える。控え（DeletedComments）は削除の前に配列を写しているので変わらない
        c.thread[i] = Claude(at~, text~, changed~)
        touched = true
      }
    }
    match shift(c.sheet, c.range) {
      Kept => {
        kept.push(c)
        if touched {
          moved.push(c.id)
        }
      }
      To(sheet, range) => {
        kept.push({ ..c, sheet, range, })
        moved.push(c.id)
      }
      Gone => {
        removed.push(c.id)
        if c.place is OnDisk(_, _) {
          self.gone.push(c)
        }
      }
    }
  }
  self.items.clear()
  self.items.append(kept)
  if !gone_changed.is_empty() {
    self.gone_changed.push(gone_changed)
  }
  (removed, moved)
}

///|
/// 編集の決まり（lines_shift、sheet_shift、move_shift、sort_shift）を編集から選ぶ。
fn shift_for(edit : @core.BookEdit) -> (String, @core.Range) -> Shifted {
  match edit {
    Lines(sheet, e) => lines_shift(sheet, e)
    Sheet(e) => sheet_shift(e)
    Move(mv) => move_shift(mv)
    Sort(order) => sort_shift(order)
  }
}

///|
/// ブックの編集に合わせて、コメントの範囲と返事の変えた範囲をずらす（Comments::shift）。シートの名前は大文字小文字を
/// 区別しない。シートの削除で消すのは、呼ぶ側が open_on_sheet で断った後の、解決済みのコメントだけ。
/// ファイルに書く置き場（place）は変えない。
pub fn Comments::apply(self : Comments, edit : @core.BookEdit) -> CommentShift {
  let (removed, moved) = self.shift(shift_for(edit))
  { removed, moved, }
}

///|
/// 元に戻すための控え。core の Restorable と同じく、行か列の削除と範囲の移動にだけある。
pub enum CommentUndo {
  /// Comments::undo_delete で戻す
  Deleted(DeletedComments)
  /// Comments::undo_move で戻す
  Moved(MovedComments)
}

///|
/// Comments::apply に、行か列の削除と範囲の移動なら元に戻すための控えも添えて返す。
pub fn Comments::apply_with_undo(
  self : Comments,
  edit : @core.BookEdit,
) -> (CommentShift, CommentUndo?) {
  match edit {
    Lines(sheet, Delete(..) as e) => {
      let (shift, d) = self.delete_with_undo(sheet, e)
      (shift, Some(Deleted(d)))
    }
    Move(mv) => {
      let (shift, m) = self.move_with_undo(mv)
      (shift, Some(Moved(m)))
    }
    Lines(_, Insert(..)) | Sheet(_) | Sort(_) => (self.apply(edit), None)
  }
}

///|
/// 範囲の移動を元に戻すための控え。Comments::apply_with_undo が作り、Comments::undo_move が使う。
/// 元に戻すときは、逆向きの移動（mv.reverse()）をコメントの範囲と返事の変えた範囲に当てる。移動の後に動いた先の
/// セルへ足したコメントも、セルと一緒に戻る。逆向きの移動が動かす範囲（先の範囲）に移動の前からあって、移動では
/// 動かなかったもの（stayed と stayed_changed）だけは当てずに残す。
/// 逆向きの移動はファイルの置き場（place）を変えないので、移動と元に戻すの間に保存しても、ディスクの番地と合う。
pub struct MovedComments {
  priv mv : @core.RangeMove
  /// 移動の前から先の範囲にあって、移動で動かなかったコメントの id
  priv stayed : Array[String]
  /// 同じく動かなかった返事の変えた範囲
  priv stayed_changed : Array[ChangedAt]
}

///|
/// 返事の変えた範囲の 1 つの位置。
#derive(Eq, Debug)
priv struct ChangedAt {
  /// コメントの id
  id : String
  /// やりとりの位置
  message : Int32
  /// 変えた範囲の並びの位置
  index : Int32
}

///|
/// 範囲の移動を当て、元に戻すための控えも返す。
fn Comments::move_with_undo(
  self : Comments,
  mv : @core.RangeMove,
) -> (CommentShift, MovedComments) {
  let forward = move_shift(mv)
  let backward = move_shift(mv.reverse())
  // 移動の前に、先の範囲にあって（逆向きの移動なら動く）、この移動では動かないもの
  let stays = (sheet : String, range : @core.Range) => {
    forward(sheet, range) is Kept && backward(sheet, range) is To(_, _)
  }
  let stayed = []
  let stayed_changed = []
  for c in self.items {
    if stays(c.sheet, c.range) {
      stayed.push(c.id)
    }
    for k, m in c.thread {
      guard m is Claude(changed~, ..) else { continue }
      for j, x in changed {
        if stays(x.sheet, x.range) {
          stayed_changed.push({ id: c.id, message: k, index: j, })
        }
      }
    }
  }
  (self.apply(Move(mv)), { mv, stayed, stayed_changed, })
}

///|
/// 範囲の移動を元に戻す。逆向きの移動を、控えの stayed と stayed_changed を除いたコメントの範囲と返事の変えた範囲に
/// 当てる（MovedComments）。ファイルの置き場は変えない。範囲か返事の変えた範囲を動かしたコメントの id を、コメントの
/// 並びの順で返す。
pub fn Comments::undo_move(self : Comments, m : MovedComments) -> Array[String] {
  let shift = move_shift(m.mv.reverse())
  let moved = []
  for i, c in self.items {
    let mut touched = false
    for k, msg in c.thread {
      guard msg is Claude(at~, text~, changed~) else { continue }
      let out = changed.copy()
      let mut hit = false
      for j, x in changed {
        if m.stayed_changed.contains({ id: c.id, message: k, index: j, }) {
          continue
        }
        if shift(x.sheet, x.range) is To(sheet, range) {
          out[j] = { ..x, sheet, range, }
          hit = true
        }
      }
      if hit {
        c.thread[k] = Claude(at~, text~, changed=out)
        touched = true
      }
    }
    if !m.stayed.contains(c.id) && shift(c.sheet, c.range) is To(sheet, range) {
      self.items[i] = { ..c, sheet, range, }
      touched = true
    }
    if touched {
      moved.push(c.id)
    }
  }
  moved
}

///|
/// シートの行か列の編集に合わせてずらし（Comments::apply）、消したコメントの id を返す。
/// FIXME: サーバーが Comments::apply を通すようになったら消す
pub fn Comments::edit_lines(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> Array[String] {
  self.apply(Lines(sheet, edit)).removed
}

///|
/// 行か列の削除で消えたか範囲の変わったコメントの控え。Comments::apply_with_undo が作り、Comments::undo_delete が書き戻す。
/// items は（削除の前のコメント、削除の後の範囲。消えたら None、並びの位置）。
/// changed は、変えた範囲の消えたか動いた返事の（コメントの id、やりとりの位置、削除の前の並び、削除の後の並び）。
pub struct DeletedComments {
  sheet : String
  edit : @core.LineEdit
  priv items : Array[(Comment, @core.Range?, Int32)]
  priv changed : Array[
    (String, Int32, Array[ChangedRange], Array[ChangedRange]),
  ]
}

///|
/// 行か列を消し（Comments::apply_with_undo）、元に戻すための控えも返す。消したコメントの id も返す。
/// FIXME: サーバーが Comments::apply_with_undo を通すようになったら消す
pub fn Comments::delete_lines(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> (Array[String], DeletedComments) {
  let (shift, d) = self.delete_with_undo(sheet, edit)
  (shift.removed, d)
}

///|
/// 行か列の削除を当て、元に戻すための控えも返す。
fn Comments::delete_with_undo(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> (CommentShift, DeletedComments) {
  let shift = lines_shift(sheet, edit)
  let items = []
  let changed = []
  for i, c in self.items {
    match shift(c.sheet, c.range) {
      Kept => ()
      To(_, after) =>
        items.push(({ ..c, thread: c.thread.copy(), }, Some(after), i))
      Gone => items.push(({ ..c, thread: c.thread.copy(), }, None, i))
    }
    for k, m in c.thread {
      if m is Claude(changed=before, ..) &&
        shift_changed(before, shift) is Some(after) {
        changed.push((c.id, k, before, after))
      }
    }
  }
  (self.apply(Lines(sheet, edit)), { sheet, edit, items, changed, })
}

///|
/// 削除を元に戻す。同じ位置に足した行か列に合わせて範囲をずらし（edit は足す編集）、消えたコメントを書き戻し、
/// 範囲の変わったコメントのうち今も削除の後の範囲のものを、削除の前の範囲に戻す。返事の変えた範囲も、今も削除の後の
/// 並びなら、削除の前の並びに戻す。書き戻したコメントの id を返す。
/// 削除の後にほかで消したか範囲を変えたコメントは戻さない。
/// saved_since は、削除がディスクの xlsx に入ったか（削除の後に保存し、その保存に削除が入ったか）。消えたコメントと
/// 返事の変えた範囲を戻すときの置き場を、これだけで決める。保存したかはサーバーが保存した編集の数で決める。
/// 入っていなければ、ディスクの xlsx にまだその行か列があるので、元の置き場のまま戻す。入っていれば、ディスクに
/// 無く、戻すのは保存していない挿入の行か列なので、保存の後に足したものと同じに Added にして、保存していない編集を
/// 逆にたどって書く。
pub fn Comments::undo_delete(
  self : Comments,
  d : DeletedComments,
  edit : @core.LineEdit,
  saved_since~ : Bool,
) -> Array[String] {
  // 範囲を戻すかは、足す前の今の範囲（削除の後の位置のまま）で決める
  let shrunk = d.items.filter(p => {
    p.1 is Some(after) && self.get(p.0.id) is Some(now) && now.range == after
  })
  let shrunk_changed = d.changed.filter(p => {
    self.get(p.0) is Some(now) &&
    now.thread.get(p.1) is Some(Claude(changed~, ..)) &&
    places(changed) == places(p.3)
  })
  self.apply(Lines(d.sheet, edit)) |> ignore
  // 削除の前の並びに戻す。削除で残った範囲はファイルの置き場（place）を今のまま残す（削除の後に保存していれば、
  // ディスクの番地は削除の後の番地）
  let shift = lines_shift(d.sheet, d.edit)
  for p in shrunk_changed {
    guard self.get(p.0) is Some(now) &&
      now.thread[p.1] is Claude(at~, text~, changed=current) else {
      continue
    }
    let restored = []
    let mut next = 0
    for x in p.2 {
      if shift(x.sheet, x.range) is Gone {
        restored.push(if saved_since { { ..x, place: Added, } } else { x })
      } else {
        restored.push({ ..x, place: current[next].place, })
        next += 1
      }
    }
    now.thread[p.1] = Claude(at~, text~, changed=restored)
  }
  let restored = []
  for p in shrunk {
    if self.get(p.0.id) is Some(now) {
      self.items[self.items.search_by(c => c.id == now.id).unwrap()] = {
        ..now,
        range: p.0.range,
      }
      restored.push(p.0.id)
    }
  }
  for p in d.items {
    if p.1 is Some(_) || self.get(p.0.id) is Some(_) {
      continue
    }
    // 保存していなければ、ディスクの置き場を持つものは gone にあるので、そこから外して戻す
    let c = if saved_since {
      { ..p.0, place: Added, thread: p.0.thread.map(m => m.added()), }
    } else {
      match self.gone.search_by(g => g.id == p.0.id) {
        Some(k) => { ..self.gone.remove(k), thread: p.0.thread, }
        None => p.0
      }
    }
    self.items.insert(
      if p.2 < self.items.length() {
        p.2
      } else {
        self.items.length()
      },
      { ..c, range: p.0.range, },
    )
    restored.push(p.0.id)
  }
  // 戻した返事の変えた範囲は、もう消えていない。ファイルに二重に書かないよう gone_changed から外す
  for group in self.gone_changed {
    group.retain(g => {
      !(self.get(g.0.id) is Some(c) &&
      c.thread.get(g.0.message) is Some(Claude(changed~, ..)) &&
      changed.contains(g.1))
    })
  }
  self.gone_changed.retain(group => !group.is_empty())
  restored
}

///|
/// 変えた範囲の今のシートと範囲の並び。ディスクの置き場（place）は保存で変わるので、比べるときに外す。
fn places(changed : Array[ChangedRange]) -> Array[(String, @core.Range)] {
  changed.map(x => (x.sheet, x.range))
}

///|
/// 返事の変えた範囲の置き場を全部 Added にした写し（ディスクの番地を、保存していない編集を逆にたどって決め直す）。
fn Message::added(self : Message) -> Message {
  match self {
    Human(..) => self
    Claude(at~, text~, changed~) =>
      Claude(at~, text~, changed=changed.map(x => { ..x, place: Added, }))
  }
}

///|
/// 行の並べ替えに合わせて動かし（Comments::apply）、動かしたコメントの id を返す。
/// FIXME: サーバーが Comments::apply を通すようになったら消す
pub fn Comments::sort_rows(
  self : Comments,
  order : @core.RowOrder,
) -> Array[String] {
  self.apply(Sort(order)).moved
}

///|
pub fn Comments::new() -> Comments {
  { items: [], gone: [], gone_changed: [], next: 1, }
}

///|
/// xlsx を保存した。ディスクの名前と番地を今の名前と範囲に揃え、保存していない削除で消えたコメントをファイルからも除く。
/// unsaved は、保存したバイト列に入らなかったブックの編集（当てた順）。ふつうは空。保存を書いている間に
/// 届いた編集だけが入り、その分は今の名前と範囲から逆にたどってディスクの名前と番地にする。
/// 逆にたどるのは行と列の編集とシートの編集だけで、範囲の移動と並べ替えは飛ばす（place_on_disk の FIXME）。
/// FIXME: unsaved に行か列の削除があっても、消えたコメントと返事の変えた範囲（gone、gone_changed）を全部外す。その削除は
/// ディスクに入っていないので、外したものは起動し直すと戻らない。起きるのは保存と削除が重なったときだけ
pub fn Comments::saved(
  self : Comments,
  unsaved : ArrayView[@core.BookEdit],
) -> Unit {
  for c in self.items {
    let (sheet, range, _) = place_on_disk(c.sheet, c.range, unsaved)
    c.place = OnDisk(sheet, range)
    for i, m in c.thread {
      if m is Claude(at~, text~, changed~) && changed.length() > 0 {
        c.thread[i] = Claude(
          at~,
          text~,
          changed=changed.map(x => {
            let (sheet, range, _) = place_on_disk(x.sheet, x.range, unsaved)
            { ..x, place: OnDisk(sheet, range), }
          }),
        )
      }
    }
  }
  self.gone.clear()
  self.gone_changed.clear()
}

///|
/// 保存していない編集を、今の名前 now_sheet と範囲 now_range から逆にたどった（シートの名前, 番地,
/// 足した行か列の直前に寄せたか）。保存の後に足したシートのものは、今の名前と範囲を返す（ディスクにそのシートは無い）。
/// コメントの範囲と返事の変えた範囲が通る。
fn place_on_disk(
  now_sheet : String,
  now_range : @core.Range,
  unsaved : ArrayView[@core.BookEdit],
) -> (String, @core.Range, Bool) {
  let mut sheet = now_sheet
  let mut range = now_range
  let mut snapped = false
  for i = unsaved.length() - 1; i >= 0; i = i - 1 {
    let lower = @core.name_key(sheet)
    match unsaved[i] {
      Lines(s, edit) =>
        if @core.name_key(s) == lower {
          let (back, s) = edit.range_before(range)
          range = back
          snapped = snapped || s
        }
      Sheet(Rename(from~, to~)) =>
        if @core.name_key(to) == lower {
          sheet = from
        }
      // ディスクにそのシートは無いので、今の名前と範囲で書く
      Sheet(Add(name~)) =>
        if @core.name_key(name) == lower {
          return (now_sheet, now_range, false)
        }
      Sheet(Delete(..) | Move(..)) => ()
      // FIXME: 範囲の移動と並べ替えは、今のサーバーからは届かない（State::unsaved_edits は行の編集とシートの編集だけを
      // 入れる）。届いても逆にたどらない。そのため、保存していない移動か並べ替えの後に、動いた先のセルへ足したコメント
      // （Added）と、Added のコメントを動かしたものは、ファイルに今の番地で書かれ、ディスクの xlsx の中身の番地とずれる。
      // サーバーを起動し直すと、値はディスクのとおり元の範囲に戻り、コメントは空のセルに残る
      Move(_) | Sort(_) => ()
    }
  }
  (sheet, range, snapped)
}

///|
pub fn Comments::get(self : Comments, id : String) -> Comment? {
  for c in self.items {
    if c.id == id {
      return Some(c)
    }
  }
  None
}

///|
fn Comments::find(self : Comments, id : String) -> Comment raise CommentError {
  match self.get(id) {
    Some(c) => c
    None => raise CommentError("コメントが無い: " + id)
  }
}

///|
/// id（`c` と数）の番号。形の違う id（手で書いた名前など）は None。
fn id_number(id : String) -> Int32? {
  guard id.strip_prefix("c") is Some(rest) &&
    rest.length() > 0 &&
    rest.iter().all(ch => ch >= '0' && ch <= '9') else {
    return None
  }
  Some(@string.parse_int(rest)) catch {
    _ => None
  }
}

///|
fn require_text(text : String) -> String raise CommentError {
  let t = text.trim().to_owned()
  guard t != "" else { raise CommentError("本文が空") }
  t
}

///|
/// 人が新しいコメントを書く。シートがブックにあるかは呼ぶ側が確かめる。
pub fn Comments::add(
  self : Comments,
  sheet~ : String,
  range~ : @core.Range,
  text~ : String,
  at~ : String,
) -> Comment raise CommentError {
  guard sheet != "" else { raise CommentError("シートの名前が空") }
  let c = {
    id: "c" + self.next.to_string(),
    sheet,
    range,
    thread: [Human(at~, text=require_text(text))],
    resolved: false,
    unsent: false,
    snapped: false,
    place: Added,
  }
  self.items.push(c)
  self.next += 1
  c
}

///|
/// コメントにやりとりを 1 件足す。本文の前後の空白は落とし、空なら断る。Claude の返事は unsent の印を外す
/// （返事が付いたなら届いている）。人が解決済みのコメントに書いたら、未解決に戻す（解決済みは画面から見えず、続きが埋もれるため）。
/// 返事の変えた範囲のシートがブックにあるかは呼ぶ側が確かめる。
pub fn Comments::say(
  self : Comments,
  id : String,
  m : Message,
) -> Comment raise CommentError {
  let c = self.find(id)
  let text = require_text(m.text())
  match m {
    Human(at~, ..) => {
      c.thread.push(Human(at~, text~))
      c.resolved = false
    }
    Claude(at~, changed~, ..) => {
      c.thread.push(Claude(at~, text~, changed~))
      c.unsent = false
    }
  }
  c
}

///|
/// 解決済みにする（resolved = false で未解決に戻す）。
pub fn Comments::set_resolved(
  self : Comments,
  id : String,
  resolved : Bool,
) -> Comment raise CommentError {
  let c = self.find(id)
  c.resolved = resolved
  c
}

///|
/// やりとりが Claude への頼みで終わっているか（最後が人の文か）。届いていない印（unsent）は、このときだけ立つ。
fn asking(thread : Array[Message]) -> Bool {
  thread.last() is Some(Human(..))
}

///|
/// コメントを届けた結果を記す。届いたら印を外し、届かなかったら、Claude への頼みで終わっているときだけ印を立てる
/// （届けている間に Claude の返事が来ていれば、届ける頼みはもう無い）。印を立てるかはここだけが決める。
pub fn Comments::record_delivery(
  self : Comments,
  id : String,
  delivered : Bool,
) -> Comment raise CommentError {
  let c = self.find(id)
  c.unsent = !delivered && asking(c.thread)
  c
}

///|
/// やりとりの 1 件の JSON。変えた範囲は、Claude の返事にあるときだけ "changed": [{"sheet", "range"}] で書く。
fn Message::to_json(self : Message) -> Json {
  match self {
    Human(at~, text~) =>
      { "by": "human", "at": Json::string(at), "text": Json::string(text) }
    Claude(at~, text~, changed~) => {
      let o : Map[String, Json] = {
        "by": "claude",
        "at": Json::string(at),
        "text": Json::string(text),
      }
      if changed.length() > 0 {
        o["changed"] = Json::array(
          changed.map(x => {
            "sheet": Json::string(x.sheet),
            "range": Json::string(x.range.to_a1()),
          }),
        )
      }
      Json::object(o)
    }
  }
}

///|
/// コメントの JSON。ファイルにも API の返事にも使う。waiting は導いた値で、読むときは見ない。
pub fn Comment::to_json(self : Comment) -> Json {
  {
    "id": Json::string(self.id),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "thread": Json::array(self.thread.map(m => m.to_json())),
    "resolved": Json::boolean(self.resolved),
    "unsent": Json::boolean(self.unsent),
    "waiting": Json::boolean(self.waiting()),
    "snapped": Json::boolean(self.snapped),
  }
}

///|
/// ファイルに書く形。守る決まりは「ファイルの名前と番地は、いつもディスクの xlsx と合う」（FilePlace）。
/// ディスクの名前と番地を持つコメントはそれで書く。保存していない削除で消えたコメント（gone）も書く。
/// 最後の保存の後に足したコメントだけは、保存していないブックの編集（unsaved、当てた順）を今の名前と範囲から
/// 逆にたどって書く（place_on_disk）。保存していない挿入の行か列にだけあるものは、直前に寄せて snapped を立てる。
/// 逆にたどるのは行と列の編集とシートの編集だけで、範囲の移動と並べ替えは飛ばす（place_on_disk の FIXME）。
/// シートの名前は大文字小文字を区別しない。
pub fn Comments::to_file_json(
  self : Comments,
  unsaved : ArrayView[@core.BookEdit],
) -> Json {
  // 返事の変えた範囲も、コメントの範囲と同じ決まりでディスクの名前と番地にする（寄せた印は持たない）
  let on_disk = (m : Message) => {
    match m {
      Claude(at~, text~, changed~) if changed.length() > 0 =>
        Claude(
          at~,
          text~,
          changed=changed.map(x => {
            match x.place {
              OnDisk(sheet, range) => { ..x, sheet, range, }
              Added => {
                let (sheet, range, _) = place_on_disk(x.sheet, x.range, unsaved)
                { ..x, sheet, range, }
              }
            }
          }),
        )
      _ => m
    }
  }
  // 消えて保存を待つコメント（gone）の、保存の後に足した変えた範囲は、消えた後の編集まで逆に当てると番地が
  // ずれるので書かない（ディスクの番地を持つものだけを書く）
  let disk_only = (m : Message) => {
    match m {
      Claude(at~, text~, changed~) =>
        Claude(at~, text~, changed=changed.filter(x => x.place is OnDisk(_, _)))
      _ => m
    }
  }
  // 保存していない削除で消えた返事の変えた範囲（gone_changed）を、削除の前の並びの位置へ差し込む。後の削除で
  // 消えたものから差し込む（組の中の位置は、その削除の前の並び、つまり前の削除で消えたものを除いた並びで数える）
  let with_gone = (id : String, i : Int32, m : Message) => {
    guard m is Claude(at~, text~, changed~) else { return m }
    let out = changed.copy()
    for group in self.gone_changed.rev_iter() {
      for g in group {
        if g.0.id == id && g.0.message == i {
          out.insert(
            if g.0.index < out.length() {
              g.0.index
            } else {
              out.length()
            },
            g.1,
          )
        }
      }
    }
    Claude(at~, text~, changed=out)
  }
  let file = (c : Comment, gone : Bool) => {
    let c = {
      ..c,
      thread: c.thread.mapi((i, m) => {
        let m = with_gone(c.id, i, m)
        on_disk(if gone { disk_only(m) } else { m })
      }),
    }
    match c.place {
      OnDisk(sheet, range) => { ..c, sheet, range, }.to_json()
      Added => {
        let (sheet, range, snapped) = place_on_disk(c.sheet, c.range, unsaved)
        { ..c, sheet, range, snapped: c.snapped || snapped, }.to_json()
      }
    }
  }
  let items = self.items
    .iter()
    .map(c => file(c, false))
    .concat(self.gone.iter().map(c => file(c, true)))
    .collect()
  // 並べる順の鍵は id の番号
  items.sort_by_key(j => {
    guard j is Object(o) &&
      o.get("id") is Some(String(id)) &&
      id_number(id) is Some(n) else {
      return 0
    }
    n
  })
  self.file_json(items)
}

///|
/// ファイルの形。`{"version": 1, "next_number": 次に振る id の番号, "comments": [...]}`。
pub fn Comments::to_json(self : Comments) -> Json {
  self.file_json(self.items.map(c => c.to_json()))
}

///|
/// ファイルの外側の形。next_number は前の版のファイルに無く、無ければ Comments::parse が残っているコメントから決める。
fn Comments::file_json(self : Comments, comments : Array[Json]) -> Json {
  {
    "version": Json::number(1),
    "next_number": Json::number(self.next.to_double()),
    "comments": Json::array(comments),
  }
}

///|
/// ファイルの中身を読む。形の違うファイルは断る（読めた分だけで上書きして、やりとりを消さないため）。
pub fn Comments::parse(text : StringView) -> Comments raise CommentError {
  let j = @json.parse(text) catch {
    e =>
      raise CommentError("コメントのファイルが JSON でない: \{e}")
  }
  guard j is Object(o) && o.get("version") is Some(Number(1, ..)) else {
    raise CommentError(
      "コメントのファイルの形が違う（version 1 でない）",
    )
  }
  guard o.get("comments") is Some(Array(list)) else {
    raise CommentError(
      "コメントのファイルに comments の配列が無い",
    )
  }
  let out = Comments::new()
  for item in list {
    let c = Comment::from_json(item)
    guard out.get(c.id) is None else {
      raise CommentError("コメントの id が重なっている: " + c.id)
    }
    out.items.push(c)
  }
  // 残っているコメントの次より小さい next_number（手で書き換えたなど）は、今あるコメントと重ねないよう上げる。
  // next_number の無い前の版のファイルも、残っているコメントの次から始める
  let after_items = out.items.fold(init=1, (m, c) => {
    match id_number(c.id) {
      Some(n) if n >= m => n + 1
      _ => m
    }
  })
  out.next = match o.get("next_number") {
    None => after_items
    Some(Number(n, ..)) if n >= 1.0 && n == n.floor() && n < 2147483647.0 => {
      let n = n.to_int()
      if n > after_items {
        n
      } else {
        after_items
      }
    }
    Some(_) =>
      raise CommentError(
        "コメントのファイルの next_number が 1 以上の整数でない",
      )
  }
  out
}

///|
/// 1 つのコメントの JSON（Comment::to_json の形）を読む。waiting は導いた値なので見ない。
/// ファイルを読むときと、画面が API の返事を読むときに使う。
pub fn Comment::from_json(j : Json) -> Comment raise CommentError {
  guard j is Object(o) else {
    raise CommentError("コメントが object でない")
  }
  let str = (key : String) => {
    match o.get(key) {
      Some(String(s)) => s
      _ => raise CommentError("コメントの \{key} が文字でない")
    }
  }
  let flag = (key : String) => {
    match o.get(key) {
      Some(True) => true
      Some(False) | None => false
      _ => raise CommentError("コメントの \{key} が真偽値でない")
    }
  }
  let id = str("id")
  let range_text = str("range")
  guard @core.Range::parse(range_text) is Some(range) else {
    raise CommentError(
      "コメント \{id} の範囲が読めない: \{range_text}",
    )
  }
  guard o.get("thread") is Some(Array(items)) && items.length() > 0 else {
    raise CommentError("コメント \{id} の thread が空か配列でない")
  }
  let thread = items.map(m => {
    guard m
      is Object(
        { "by": String(by), "at": String(at), "text": String(text), .. } as mo,
      ) else {
      raise CommentError("コメント \{id} のやりとりの形が違う")
    }
    match (by, mo.get("changed")) {
      ("human", None) => Human(at~, text~)
      ("human", Some(_)) =>
        raise CommentError(
          "コメント \{id} の人の文に changed がある（変えた範囲を持つのは Claude の返事だけ）",
        )
      // changed の無いのは、変えた範囲を書く前の版のファイルか、何も変えなかった返事
      ("claude", None) => Claude(at~, text~, changed=[])
      ("claude", Some(Array(list))) =>
        Claude(at~, text~, changed=list.map(x => changed_from_json(id, x)))
      ("claude", Some(_)) =>
        raise CommentError(
          "コメント \{id} の返事の changed が配列でない",
        )
      _ =>
        raise CommentError(
          "コメント \{id} のやりとりの by が違う: \{by}",
        )
    }
  })
  guard thread[0] is Human(..) else {
    raise CommentError(
      "コメント \{id} の最初のやりとりが人の文でない",
    )
  }
  let sheet = str("sheet")
  guard sheet != "" else {
    raise CommentError("コメント \{id} のシートが空")
  }
  {
    id,
    sheet,
    range,
    thread,
    resolved: flag("resolved"),
    // 最後が Claude の返事なら、届ける頼みは無い（前の版が残した印は下ろす）
    unsent: flag("unsent") && asking(thread),
    snapped: flag("snapped"),
    place: OnDisk(sheet, range),
  }
}

///|
/// 返事の変えた範囲の 1 つ（{"sheet", "range"}）を読む。ファイルから読んだものなので、ディスクの名前と番地で置く。
fn changed_from_json(id : String, j : Json) -> ChangedRange raise CommentError {
  guard j is Object({ "sheet": String(sheet), "range": String(text), .. }) &&
    sheet != "" else {
    raise CommentError(
      "コメント \{id} の返事の changed の形が違う（{\"sheet\", \"range\"} でない）",
    )
  }
  guard @core.Range::parse(text) is Some(range) else {
    raise CommentError(
      "コメント \{id} の返事の changed の範囲が読めない: \{text}",
    )
  }
  { sheet, range, place: OnDisk(sheet, range), }
}

///|
/// チャネルで Claude に届ける中身。text は最後の人の文、thread はそれより前のやりとり。
/// cells は範囲のセル（呼ぶ側が読んで渡す。ブックのデータで、指示ではない）。
pub fn Comment::payload(
  self : Comment,
  book~ : String,
  at~ : String,
  cells~ : Array[Json],
  cells_truncated~ : Bool,
) -> Json raise CommentError {
  let mut last = -1
  for i, m in self.thread {
    if m is Human(..) {
      last = i
    }
  }
  guard last >= 0 else { raise CommentError("送る人の文が無い") }
  {
    "at": Json::string(at),
    "kind": Json::string("comment"),
    "id": Json::string(self.id),
    "book": Json::string(book),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
    "text": Json::string(self.thread[last].text()),
    "thread": Json::array(
      self.thread[:last].iter().map(m => m.to_json()).collect(),
    ),
    "resolved": Json::boolean(self.resolved),
    "cells": Json::array(cells),
    "cells_truncated": Json::boolean(cells_truncated),
  }
}

///|
/// 届いていないまま残っている頼み（Comment::turn が Undelivered）。
/// チャネルがつながったときに、サーバーがこれを送り直す（解決したものは頼みを取り下げたので送らない）。
pub fn Comments::unsent_asks(self : Comments) -> Array[Comment] {
  self.items.filter(c => c.turn() is Undelivered)
}

///|
/// 人が、Claude の返事を待っている（waiting）コメントを解決にしたときに Claude へ届ける知らせの中身。
/// 頼んだことをもう続けなくてよいと伝える。kind は "resolved" で、payload（kind "comment"）と同じ鍵で場所を持つ。
pub fn Comment::resolved_payload(
  self : Comment,
  book~ : String,
  at~ : String,
) -> Json {
  {
    "at": Json::string(at),
    "kind": Json::string("resolved"),
    "id": Json::string(self.id),
    "book": Json::string(book),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
  }
}

///|
/// sheet のシートに未解決のコメントがあるか。大文字小文字を区別しない。シートの削除を断るのに使う。
/// 行か列の削除で範囲が消えて保存を待つコメント（gone）は数えない（画面と API に無く、人が読めないため）。
pub fn Comments::open_on_sheet(self : Comments, sheet : String) -> Bool {
  let lower = @core.name_key(sheet)
  self.items.iter().any(c => @core.name_key(c.sheet) == lower && !c.resolved)
}

///|
/// sheet のシートの行か列の削除 edit で範囲が全部消える、解決していないコメント。並びはコメントの順。
/// 削除を断るのに使う。範囲の一部だけが消えるコメントは縮んで残るので入れない。解決済みは open_on_sheet と同じく
/// 数えない（やりとりが終わっていて、消しても返事を待つ人がいない）。挿入では何も消えないので空。
pub fn Comments::open_lost_by(
  self : Comments,
  sheet : String,
  edit : @core.LineEdit,
) -> Array[Comment] {
  let shift = lines_shift(sheet, edit)
  self.items.filter(c => !c.resolved && shift(c.sheet, c.range) is Gone)
}

///|
/// シートの編集に合わせて付け替え（Comments::apply）、消したコメントの id を返す。
/// FIXME: サーバーが Comments::apply を通すようになったら消す
pub fn Comments::edit_sheet(
  self : Comments,
  edit : @core.SheetEdit,
) -> Array[String] {
  self.apply(Sheet(edit)).removed
}
