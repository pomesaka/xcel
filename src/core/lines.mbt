///|
/// 行の挿入と削除。シートのセル、行の情報、結合、条件付き書式と入力規則の範囲、固定、オートフィルターを
/// ずらし、ブックのどこかの式（セル、条件付き書式、入力規則、定義された名前）がそのシートを指していれば、
/// その参照もずらす。式の参照をずらす決まりは src/formula が持つので、呼ぶ側が rewrite で渡す。
///
/// ずらし方は Excel に合わせる。
/// - 挿入: at より下の行は count だけ下へ。at をまたぐ範囲（始まりが at より上で、終わりが at 以下）は伸びる。
///   始まりがちょうど at の範囲は、伸びずに下へ動く
/// - 削除: 消える行の中のセル、結合、範囲の部分は消える。範囲は残った部分に縮み、全部が消えたら無くなる。
///   式の参照で全部が消えたものは #REF! になる（src/formula）
/// - 挿入した行は、すぐ上の行（at が 0 なら下の行）の書式（行の情報と、セルの書式の番号）を写す。値と式は写さない。
///   Excel の挿入の既定（上と同じ書式を適用）に合わせる
#derive(Eq, Debug)
pub(all) enum LineEdit {
  /// at（0 から数えた行か列）の前に count 行か列を入れる
  Insert(axis~ : Axis, at~ : Int32, count~ : Int32, across~ : Across)
  /// at から count 行か列を消す
  Delete(axis~ : Axis, at~ : Int32, count~ : Int32, across~ : Across)
}

///|
/// 編集でずらす所の、直交する軸の幅。行の編集なら列の範囲、列の編集なら行の範囲。
/// Whole は行全体か列全体の編集。Band は Excel の「セルの挿入」と「セルの削除」で、帯の中のセルだけを軸に沿ってずらし、
/// 帯の外のセル、行の情報（高さ、隠れ）、列の幅、固定は動かさない。
#derive(Eq, Debug)
pub(all) enum Across {
  Whole
  /// first から last（両端を含む、0 から数える）
  Band(first~ : Int32, last~ : Int32)
}

///|
/// 編集の軸。行の挿入と削除は Rows、列は Cols。ずらし方の決まりは軸の座標に同じく当てる。
#derive(Eq, Debug)
pub(all) enum Axis {
  Rows
  Cols
}

///|
/// 編集の軸の座標の上限（行なら MAX_ROWS、列なら MAX_COLS）。
fn LineEdit::limit(self : LineEdit) -> Int32 {
  match self {
    Insert(axis=Rows, ..) | Delete(axis=Rows, ..) => MAX_ROWS
    Insert(axis=Cols, ..) | Delete(axis=Cols, ..) => MAX_COLS
  }
}

///|
/// 編集の軸。
pub fn LineEdit::axis(self : LineEdit) -> Axis {
  match self {
    Insert(axis~, ..) | Delete(axis~, ..) => axis
  }
}

///|
/// セルの、編集の軸の座標（行の編集なら行、列なら列）。
pub fn LineEdit::pos(self : LineEdit, c : CellRef) -> Int32 {
  match self.axis() {
    Rows => c.row
    Cols => c.col
  }
}

///|
/// セルの、編集の軸の座標を i にしたセル。
fn LineEdit::with_pos(self : LineEdit, c : CellRef, i : Int32) -> CellRef {
  match self.axis() {
    Rows => { ..c, row: i, }
    Cols => { ..c, col: i, }
  }
}

///|
/// セルが移る先。消えるセルと、挿入でシートの端の外へ出るセルは None。
pub fn LineEdit::cell(self : LineEdit, c : CellRef) -> CellRef? {
  if !self.in_band(c) {
    return Some(c)
  }
  self.index(self.pos(c)).map(i => self.with_pos(c, i))
}

///|
/// 編集の後のセルが、編集の前にいた場所（cell の逆）。挿入した行か列のセルは None。
pub fn LineEdit::cell_before(self : LineEdit, c : CellRef) -> CellRef? {
  if !self.in_band(c) {
    return Some(c)
  }
  self.index_before(self.pos(c)).map(i => self.with_pos(c, i))
}

///|
/// ずらす所の直交する幅。
pub fn LineEdit::across(self : LineEdit) -> Across {
  match self {
    Insert(across~, ..) | Delete(across~, ..) => across
  }
}

///|
/// セルの、直交する軸の座標（行の編集なら列、列の編集なら行）。
fn LineEdit::cross(self : LineEdit, c : CellRef) -> Int32 {
  match self.axis() {
    Rows => c.col
    Cols => c.row
  }
}

///|
/// セルが、ずらす帯の中か。Whole ならどのセルも中。
pub fn LineEdit::in_band(self : LineEdit, c : CellRef) -> Bool {
  match self.across() {
    Whole => true
    Band(first~, last~) => {
      let x = self.cross(c)
      first <= x && x <= last
    }
  }
}

///|
/// 範囲の直交する幅が、帯とどう重なるか。
priv enum BandCover {
  /// 全部が帯の中（Whole なら、どの範囲もこれ）
  Inside
  /// 全部が帯の外
  Outside
  /// 一部だけが帯の中
  Partly
}

///|
fn LineEdit::cover(self : LineEdit, r : Range) -> BandCover {
  match self.across() {
    Whole => Inside
    Band(first~, last~) => {
      let (lo, hi) = (self.cross(r.start), self.cross(r.end))
      if first <= lo && hi <= last {
        Inside
      } else if hi < first || lo > last {
        Outside
      } else {
        Partly
      }
    }
  }
}

///|
/// 範囲の直交する幅が、全部帯の中か（Whole なら、どの範囲も中）。帯の編集が動かすのは、この範囲だけ。
pub fn LineEdit::covers(self : LineEdit, r : Range) -> Bool {
  self.cover(r) is Inside
}

///|
/// 帯の全部（軸に沿っては端から端まで）の範囲。Whole なら None。
fn LineEdit::band_range(self : LineEdit) -> Range? {
  guard self.across() is Band(first~, last~) else { return None }
  match self.axis() {
    Rows =>
      Some({
        start: { row: 0, col: first, },
        end: { row: MAX_ROWS - 1, col: last, },
      })
    Cols =>
      Some({
        start: { row: first, col: 0, },
        end: { row: last, col: MAX_COLS - 1, },
      })
  }
}

///|
/// セルの挿入と削除の向き（Excel の「セルの挿入」と「セルの削除」のダイアログ）。
#derive(Eq, Debug)
pub(all) enum CellShift {
  /// 挿入して、下へずらす
  Down
  /// 挿入して、右へずらす
  Right
  /// 削除して、上へ詰める
  Up
  /// 削除して、左へ詰める
  Left
}

///|
/// 範囲 range にセルを挿入するか、range のセルを削除する編集。下へずらす挿入は、range の行の数だけ行を足す編集を
/// range の列の帯に限ったもの。右と左は列の編集で、帯は range の行。
pub fn LineEdit::cells(range : Range, shift : CellShift) -> LineEdit {
  let rows = Band(first=range.start.col, last=range.end.col)
  let cols = Band(first=range.start.row, last=range.end.row)
  let n_rows = range.end.row - range.start.row + 1
  let n_cols = range.end.col - range.start.col + 1
  match shift {
    Down => Insert(axis=Rows, at=range.start.row, count=n_rows, across=rows)
    Up => Delete(axis=Rows, at=range.start.row, count=n_rows, across=rows)
    Right => Insert(axis=Cols, at=range.start.col, count=n_cols, across=cols)
    Left => Delete(axis=Cols, at=range.start.col, count=n_cols, across=cols)
  }
}

///|
/// 編集の後の範囲を、編集の前の番地に戻す。Bool は、範囲が全部この挿入で足した行の中にあり、
/// 戻す先が無いので、挿入の直前の行（1 行目への挿入なら 1 行目）に寄せたか。
/// 範囲の一部が足した行にかかるときは、足した行を除いた部分に縮める。消した行を挟む範囲は、消した行の分だけ伸ばす
/// （編集で縮んだ範囲を元に戻す）。range（編集を当てる向き）の逆。
pub fn LineEdit::range_before(self : LineEdit, r : Range) -> (Range, Bool) {
  // 帯を一部だけ含むか帯の外の範囲は、range が動かさない
  guard self.cover(r) is Inside else { return (r, false) }
  let first = self.pos(r.start)
  let last = self.pos(r.end)
  let back = (f : Int32, l : Int32) => {
    start: self.with_pos(r.start, f),
    end: self.with_pos(r.end, l),
  }
  match self {
    Delete(at~, count~, ..) => {
      // 消した行の直後から始まる範囲と、消した行を挟む範囲の終わりは、どちらも count だけ戻す
      let up = (i : Int32) => if i >= at { i + count } else { i }
      (back(up(first), up(last)), false)
    }
    Insert(at~, count~, ..) => {
      let added_end = at + count
      let f = if first < at {
        first
      } else if first < added_end {
        at
      } else {
        first - count
      }
      let l = if last < at {
        last
      } else if last < added_end {
        at - 1
      } else {
        last - count
      }
      if f <= l {
        (back(f, l), false)
      } else {
        let i = if at > 0 { at - 1 } else { 0 }
        (back(i, i), true)
      }
    }
  }
}

///|
/// 編集を全部当てた後の範囲を、編集の前の番地に戻す。edits は当てた順で、後ろから逆に当てる。
/// Bool は、どこかで足した行に寄せたか（LineEdit::range_before）。
pub fn range_before(edits : ArrayView[LineEdit], r : Range) -> (Range, Bool) {
  let mut out = r
  let mut snapped = false
  for i = edits.length() - 1; i >= 0; i = i - 1 {
    let (back, s) = edits[i].range_before(out)
    out = back
    snapped = snapped || s
  }
  (out, snapped)
}

///|
/// 編集で中身が動くか消える所の全部（行の編集なら編集の行から下の全部、列なら編集の列から右の全部。帯の編集なら帯の中だけ）。
pub fn LineEdit::below(self : LineEdit) -> Range {
  let at = match self {
    Insert(at~, ..) | Delete(at~, ..) => at
  }
  let whole : Range = {
    start: { row: 0, col: 0, },
    end: { row: MAX_ROWS - 1, col: MAX_COLS - 1, },
  }
  let below = { ..whole, start: self.with_pos(whole.start, at), }
  match self.band_range() {
    Some(band) => below.intersect(band).unwrap_or(below)
    None => below
  }
}

///|
/// 編集が範囲の中か。count は 1 以上、位置は軸の上限（MAX_ROWS か MAX_COLS）の中。
pub fn LineEdit::check(self : LineEdit) -> Result[Unit, ModelError] {
  let (at, count) = match self {
    Insert(at~, count~, ..) | Delete(at~, count~, ..) => (at, count)
  }
  let max = self.limit()
  let what = match self.axis() {
    Rows => "行"
    Cols => "列"
  }
  guard count >= 1 && at >= 0 && at < max && count <= max else {
    return Err(OutOfBounds("\{what}の編集 at=\{at} count=\{count}"))
  }
  if self is Delete(..) && at + count > max {
    return Err(OutOfBounds("\{what}の削除 at=\{at} count=\{count}"))
  }
  if self.across() is Band(first~, last~) {
    let cross_max = match self.axis() {
      Rows => MAX_COLS
      Cols => MAX_ROWS
    }
    guard first >= 0 && first <= last && last < cross_max else {
      return Err(
        OutOfBounds("\{what}の編集の帯 first=\{first} last=\{last}"),
      )
    }
  }
  Ok(())
}

///|
/// 軸の座標（行の編集なら行、列なら列）が移る先。消える所と、挿入でシートの端の外へ出る所は None。
pub fn LineEdit::index(self : LineEdit, row : Int32) -> Int32? {
  match self {
    Insert(at~, count~, ..) =>
      if row < at {
        Some(row)
      } else if row + count < self.limit() {
        Some(row + count)
      } else {
        None
      }
    Delete(at~, count~, ..) =>
      if row < at {
        Some(row)
      } else if row < at + count {
        None
      } else {
        Some(row - count)
      }
  }
}

///|
/// 軸の座標の範囲（first から last、両端を含む）が移る先。全部が消えるか、全部がシートの端の外へ出れば None。
/// 挿入で終わりが端を越える範囲は、端で止める（`A1:A1048576` は、上に入れてもそのまま）。
pub fn LineEdit::span(
  self : LineEdit,
  first : Int32,
  last : Int32,
) -> (Int32, Int32)? {
  let max = self.limit() - 1
  let clamp = (n : Int32) => if n > max { max } else { n }
  match self {
    Insert(at~, count~, ..) =>
      if first >= at {
        if first + count > max {
          None
        } else {
          Some((first + count, clamp(last + count)))
        }
      } else if last >= at {
        Some((first, clamp(last + count)))
      } else {
        Some((first, last))
      }
    Delete(at~, count~, ..) => {
      let gone_last = at + count - 1
      if last < at {
        Some((first, last))
      } else if first > gone_last {
        Some((first - count, last - count))
      } else {
        let f = if first < at { first } else { at }
        let l = if last > gone_last { last - count } else { at - 1 }
        if l < f {
          None
        } else {
          Some((f, l))
        }
      }
    }
  }
}

///|
/// 編集の後の行が、編集の前にいた行（LineEdit::row の逆）。挿入した行は None。
pub fn LineEdit::index_before(self : LineEdit, row : Int32) -> Int32? {
  match self {
    Insert(at~, count~, ..) =>
      if row < at {
        Some(row)
      } else if row < at + count {
        None
      } else {
        Some(row - count)
      }
    Delete(at~, count~, ..) =>
      if row < at {
        Some(row)
      } else {
        Some(row + count)
      }
  }
}

///|
/// 編集の並びのうち行全体と列全体の編集（Whole）だけを順に当てた後に、axis の座標（行か列）が移る先。
/// ほかの軸の編集は飛ばす（行と列の動きは互いに依らない）。帯の編集（セルの挿入と削除）も飛ばす。帯の編集は行全体と
/// 列全体を動かさないので、行の情報、列の情報、部品の中の行の位置はこれで決まる。セルの位置は cell_after で求める。
/// 途中で消えれば None。
pub fn whole_index_after(
  edits : ArrayView[LineEdit],
  axis : Axis,
  i : Int32,
) -> Int32? {
  let mut r = i
  for e in edits {
    if e.axis() != axis || e.across() is Band(..) {
      continue
    }
    match e.index(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(r)
}

///|
/// 編集の並びを順に当てた後に、セルが移る先。途中で消えれば None。
pub fn cell_after(edits : ArrayView[LineEdit], c : CellRef) -> CellRef? {
  let mut r = c
  for e in edits {
    match e.cell(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(r)
}

///|
/// 編集の並びを順に当てた後に、範囲が移る先。途中で全部消えれば None。
pub fn range_after(edits : ArrayView[LineEdit], range : Range) -> Range? {
  let mut r = range
  for e in edits {
    match e.range(r) {
      Some(x) => r = x
      None => return None
    }
  }
  Some(r)
}

///|
/// 範囲が移る先。軸に沿ってだけ動かす（行の編集なら列は変えない）。
/// 帯（Band）の編集では、直交する幅が全部帯の中の範囲だけを動かし、帯の外と、帯を一部だけ含む範囲は変えない。
/// FIXME: 帯を一部だけ含む範囲を変えないことを、Excel の実機で確かめていない（Microsoft の文書に記述が無い）
pub fn LineEdit::range(self : LineEdit, r : Range) -> Range? {
  guard self.cover(r) is Inside else { return Some(r) }
  self
  .span(self.pos(r.start), self.pos(r.end))
  .map(s => {
    start: self.with_pos(r.start, s.0),
    end: self.with_pos(r.end, s.1),
  })
}

///|
/// 範囲の並び（条件付き書式と入力規則の sqref）を移す。消えた範囲は落とす。
/// 帯の編集では、帯を一部だけ含む範囲を帯の中と外に分け、中だけを動かす。中の部分が動かない（挿入と削除の位置より手前）なら分けない。
/// FIXME: sqref を分けることを、Excel の実機で確かめていない（フォーラムの利用者の報告だけ）
fn LineEdit::ranges(self : LineEdit, rs : Array[Range]) -> Array[Range] {
  let out = []
  for r in rs {
    match (self.cover(r), self.band_range()) {
      (Partly, Some(band)) => {
        guard r.intersect(band) is Some(inside) else {
          out.push(r)
          continue
        }
        let moved = self.range(inside)
        if moved == Some(inside) {
          out.push(r)
          continue
        }
        if moved is Some(m) {
          out.push(m)
        }
        out.append(r.subtract(band))
      }
      _ => if self.range(r) is Some(m) { out.push(m) }
    }
  }
  // 帯の編集で変わった並びは、隣り合ってつながる範囲を 1 つにまとめる。分けた範囲は、挿入を同じ帯の削除で戻すと
  // 隣り合って戻るので、まとめないと編集と元に戻すをくり返すほど sqref が長くなる。変わらない並びは元のまま書き戻す
  if self.across() is Band(..) && out != rs {
    coalesce(out)
  } else {
    out
  }
}

///|
/// 範囲の並びのうち、同じ列の幅で上下に、または同じ行の幅で左右に隣り合う（重なる）2 つを 1 つにまとめ、
/// まとまらなくなるまで続ける。並びの順は、まとめた先（前にある方）の位置に残す。
fn coalesce(rs : Array[Range]) -> Array[Range] {
  let out = rs.copy()
  let mut merged = true
  while merged {
    merged = false
    for i = 0; i < out.length() && !merged; i = i + 1 {
      for j = i + 1; j < out.length(); j = j + 1 {
        let (a, b) = (out[i], out[j])
        let cols = a.start.col == b.start.col && a.end.col == b.end.col
        let rows = a.start.row == b.start.row && a.end.row == b.end.row
        let touch_rows = a.start.row <= b.end.row + 1 &&
          b.start.row <= a.end.row + 1
        let touch_cols = a.start.col <= b.end.col + 1 &&
          b.start.col <= a.end.col + 1
        if (cols && touch_rows) || (rows && touch_cols) {
          out[i] = {
            start: {
              row: @cmp.minimum(a.start.row, b.start.row),
              col: @cmp.minimum(a.start.col, b.start.col),
            },
            end: {
              row: @cmp.maximum(a.end.row, b.end.row),
              col: @cmp.maximum(a.end.col, b.end.col),
            },
          }
          out.remove(j) |> ignore
          merged = true
          break
        }
      }
    }
  }
  out
}

///|
/// 範囲が編集で切れるか（配列数式の範囲は、Excel と同じく一部だけを動かさない）。
/// 挿入は範囲の中（始まりの下から終わりまで）に入れるとき、削除は範囲の一部だけを消すとき。
/// 帯の編集では、帯の外の範囲は切れない。帯を一部だけ含む範囲は、動く所（at から先）に掛かれば切れる。
pub fn LineEdit::splits(self : LineEdit, r : Range) -> Bool {
  match self.cover(r) {
    Outside => return false
    Partly => {
      let at = match self {
        Insert(at~, ..) | Delete(at~, ..) => at
      }
      return self.pos(r.end) >= at
    }
    Inside => ()
  }
  match self {
    Insert(at~, ..) => self.pos(r.start) < at && at <= self.pos(r.end)
    Delete(at~, count~, ..) => {
      let gone_last = at + count - 1
      let (first, last) = (self.pos(r.start), self.pos(r.end))
      let overlaps = first <= gone_last && last >= at
      let whole = first >= at && last <= gone_last
      overlaps && !whole
    }
  }
}

///|
/// 帯の編集が、帯を一部だけ含む範囲の動く所（at から先）に掛かるか。結合、こぼれる式、オートフィルターは、
/// 全部が帯の中なら一緒に動かせるが、一部だけが動くと形が崩れるので、Excel と同じく断る。
/// FIXME: Excel の実機で、どの範囲を断るか（文言も）確かめていない
fn LineEdit::cuts(self : LineEdit, r : Range) -> Bool {
  self.cover(r) is Partly && self.splits(r)
}

///|
/// 式の綴りの書き換え。(式, 式のあるシートの名前, 相対の参照を先に動かす行の数, 列の数) を受け取り、
/// 編集に合わせて参照をずらした式を返す。変わらない式は元の綴りのまま、読めない式は None。
/// 相対の行と列の数は、条件付き書式と入力規則の式のためにある。これらの式は範囲の左上のセルに書いたものとして読むので、
/// 左上の範囲が消えて範囲の始まりが変わるときは、新しい始まりのセルから見た式に直してからずらす。
pub type FormulaRewrite = (String, String, Int32, Int32) -> String?

///|
/// 式の綴りを、式のあるセルから (行の数, 列の数) ずらしたセルの式にする（セルの式のコピーと同じく、`$` の無い行と列だけが動く）。
/// ずらさないなら元の綴りのまま、読めない式は None。表の計算列の式を、最初のデータの行から別の行へ写すのに使う。
pub type FormulaShift = (String, Int32, Int32) -> String?

///|
/// 行の編集で変わった式のセル。計算し直す式を決めるのに使う。位置は編集の後。
#derive(Eq, Debug)
pub(all) struct LineEditReport {
  /// 式の綴りが変わったセル（参照がずれたか、#REF! になった）
  rewritten : Array[(String, CellRef)]
  /// 位置が変わった式のセル（綴りは変わらないこともある。ROW() のように位置で値の変わる式がある）
  moved : Array[(String, CellRef)]
  /// 中身が動いたか消えたかもしれない範囲（編集したシートの、編集の行から下の全部）。綴りの変わらない式
  /// （`SUM(A:A)`、INDEX で引く式）も、この範囲を読むなら値が変わったものとして計算し直すのに使う。
  /// WHY セルごとに並べない: 書式だけのセルも含めると実際のブックで 84 万件になり、下流を探すのに 200ms かかった
  shifted : Array[(String, Range)]
}

///|
/// ブックの行の編集。sheet のシートの行を動かし、ブック中の式の参照をずらす。
/// 確かめてから一度に変えるので、断るときはブックを変えない。断るのは、シートが無い、編集が範囲の外、
/// 配列数式の範囲を切る、値か式のあるセルが挿入でシートの端の外へ出る、読めない式がある、のとき。
/// 編集は記録し（line_edits）、xlsx の書き戻しが、開いたときの部品に同じ編集を当て直すのに使う。
pub fn Workbook::apply_line_edit(
  self : Workbook,
  sheet : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[LineEditReport, ModelError] {
  self.line_edit_with_plans(sheet, edit, rewrite, shift?).map(p => p.0)
}

///|
/// apply_line_edit の本体。当てた計画も返す（削除の控えが、式の前の綴りを読むのに使う）。
fn Workbook::line_edit_with_plans(
  self : Workbook,
  sheet : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[(LineEditReport, Array[SheetPlan]), ModelError] {
  guard self.find_index(sheet) is Some(i) else { return Err(NoSheet(sheet)) }
  if edit.check() is Err(e) {
    return Err(e)
  }
  let target = self.sheets[i]
  let name = target.name()
  let plans : Array[SheetPlan] = []
  for s in self.sheets {
    match
      (Ok(s.plan_line_edit(name, edit, rewrite, shift?)) catch {
        EditRefused(e) => Err(e)
      }) {
      Ok(p) => plans.push(p)
      Err(e) => return Err(e)
    }
  }
  let names = match
    rewrite_defined_names(
      self.defined_names,
      self.sheets.map(s => s.name()),
      rewrite,
    ) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  let report = { rewritten: [], moved: [], shifted: [], }
  for k, s in self.sheets {
    s.commit_line_edit(plans[k], report)
  }
  self.defined_names.clear()
  self.defined_names.append(names)
  self.line_edits.push((name, edit))
  Ok((report, plans))
}

///|
/// これまでに当てた行の編集（シートの名前と編集）を当てた順に。
pub fn Workbook::line_edits(self : Workbook) -> Array[(String, LineEdit)] {
  self.line_edits.copy()
}

///|
/// 定義された名前の並びに、行の編集を当てた結果。xlsx の書き戻しが、開いたときの名前に当て直すのに使う。
/// sheet_names はブックのシートの名前の並び（localSheetId を名前に引くため）。
pub fn rewrite_defined_names(
  names : Array[DefinedName],
  sheet_names : Array[String],
  rewrite : FormulaRewrite,
) -> Result[Array[DefinedName], ModelError] {
  let out = []
  for d in names {
    let home = match d.local_sheet {
      Some(k) if k >= 0 && k < sheet_names.length() => sheet_names[k]
      _ => ""
    }
    let f = rewrite_with(
      rewrite,
      d.formula,
      home,
      0,
      0,
      "定義された名前 \{d.name}",
    ) catch {
      EditRefused(e) => return Err(e)
    }
    out.push({ ..d, formula: f, })
  }
  Ok(out)
}

///|
/// 行の編集を断る理由。中の関数は raise で抜け、公開の関数が Result に直す。
priv suberror EditRefused {
  EditRefused(ModelError)
}

///|
fn rewrite_with(
  rewrite : FormulaRewrite,
  formula : String,
  home : String,
  drow : Int32,
  dcol : Int32,
  place : String,
) -> String raise EditRefused {
  match rewrite(formula, home, drow, dcol) {
    Some(f) => f
    None => raise EditRefused(UnreadableFormula(place, formula))
  }
}

///|
/// 場所で選ぶ式の書き換え（plan_line_edit の placed）。セルの式はシートの名前とセルの位置で、表の計算列と集計の式は表で選ぶ。
priv struct PlacedRewrite {
  cell : (String, CellRef) -> FormulaRewrite
  table : (Table) -> FormulaRewrite
}

///|
/// 1 枚のシートに当てる変更。plan_line_edit が確かめながら作り、commit_line_edit が当てる。
priv struct SheetPlan {
  /// 行を動かすシートか（編集したシート）
  moves : Bool
  /// 動かした後の行（行の番号から、行の情報とセル）。moves でなければ空で、元の行のまま
  rows : Array[(Int32, RowData)]
  /// 式の綴りを書き換えるセル（編集の後の位置）と新しい式と、前の綴り
  formulas : Array[(CellRef, Formula, String)]
  /// 位置が変わった式のセル（編集の後の位置）
  moved : Array[CellRef]
  /// 中身が動いたか消えたかもしれない範囲。moves のときだけ
  shifted : Range?
  /// 動かした後の列の情報。列を動かすシート（moves で列の編集）のときだけ
  columns : Array[ColumnInfo]?
  merges : Array[Range]
  freeze : Freeze?
  auto_filter : AutoFilter?
  /// 動かした後の表。足した列の見出しのセルは commit_line_edit が書く
  tables : Array[Table]
  conditional_formats : Array[ConditionalFormat]
  validations : Array[DataValidation]
}

///|
/// このシートに行の編集を当てた結果を作る（シートは変えない）。edited は行を動かすシートの名前。
/// 編集の当て直し（xlsx の書き戻し）からも呼ぶので、ブックに属さないシートにも使える。
/// placed があれば、セルの式と表の式は、場所で選んだ書き換えで書く（列の名前の変更。Workbook::rename_table_column）。
/// 条件付き書式と入力規則の式は、いつも rewrite で書く。
fn Sheet::plan_line_edit(
  self : Sheet,
  edited : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  placed? : PlacedRewrite,
  shift? : FormulaShift,
) -> SheetPlan raise EditRefused {
  let cell_rewrite = (at : CellRef) => {
    match placed {
      Some(p) => (p.cell)(self.name, at)
      None => rewrite
    }
  }
  let table_rewrite = (t : Table) => {
    match placed {
      Some(p) => (p.table)(t)
      None => rewrite
    }
  }
  let moves = self.name.to_lower() == edited.to_lower()
  let by_rows = edit.axis() is Rows
  // 帯の編集（セルの挿入と削除）は、行の情報と列の情報を動かさず、セルだけを行き先の行へ置き直す
  let band = edit.across() is Band(..)
  // 帯の編集で、置き直したセル。行の番号から
  let placed : Map[Int32, RowCells] = Map([])
  let place_cell = (t : CellRef, cell : Cell) => {
    match placed.get(t.row) {
      Some(cs) => cs.set(t.col, cell)
      None => {
        let cs = RowCells::new()
        cs.set(t.col, cell)
        placed[t.row] = cs
      }
    }
  }
  // 動かした後の行。行の番号から（行の情報、セル）。列の編集では行の番号と行の情報は変わらない
  let rows : Array[(Int32, RowData)] = []
  let formulas : Array[(CellRef, Formula, String)] = []
  let moved : Array[CellRef] = []
  let mut failure : ModelError? = None
  self.rows.each(fn(row, data) {
    if failure is Some(_) {
      return
    }
    let row_to = if moves && by_rows && !band {
      edit.index(row)
    } else {
      Some(row)
    }
    let cells = RowCells::new()
    // 式の無いセルで見ることは、消えるか端の外へ出るときに断ることと、列の編集で並べ直すことだけ。
    // 動かさないシートと、行の行き先がある行（行の編集は行を丸ごと動かす）では、式の無いセルを見なくてよい
    let skip_values = !moves || (by_rows && !band && row_to is Some(_))
    // 書式の帯のセルには式が無いので、見なくてよいなら中身のセルだけをなめる
    let row_cells = if skip_values {
      data.cells.content()
    } else {
      data.cells.iter(self.blanks)
    }
    for p in row_cells {
      let (col, cell) = p
      if skip_values && cell.formula is None {
        continue
      }
      let at : CellRef = { row, col, }
      // 断るときだけ使う。セルの数だけ文字を作らない
      let place = () => "\{self.name}!\{at.to_a1()}"
      // 配列数式の範囲の一部だけを動かすか消す編集は、式のセルが消える行にあっても断る
      if moves &&
        cell.formula is Some({ kind: Array(range), .. }) &&
        edit.splits(range) {
        failure = Some(SplitsArray(place(), range))
        return
      }
      let to = if moves { edit.cell(at) } else { Some(at) }
      match (to, cell.formula) {
        (None, _) =>
          // 消えるセル。挿入で端の外へ出るのは、値か式があれば断る
          if edit is Insert(..) &&
            (cell.formula is Some(_) || cell.value != Empty) {
            failure = Some(
              OutOfBounds(
                "\{place()} が挿入でシートの端の外へ出る",
              ),
            )
            return
          }
        (Some(t), Some(f)) => {
          let new_kind = match f.kind {
            Normal => Normal
            Array(range) =>
              if moves {
                Array(edit.range(range).unwrap_or(range))
              } else {
                Array(range)
              }
            // こぼれる式は、範囲の中の編集も断らない。ずらした範囲は calc が持ち主を計算し直して決め直す
            Spill(range) =>
              if moves && edit.cuts(range) {
                failure = Some(SplitsSpill(place(), range))
                return
              } else if moves {
                Spill(edit.range(range).unwrap_or({ start: t, end: t, }))
              } else {
                Spill(range)
              }
          }
          match cell_rewrite(at)(f.text, self.name, 0, 0) {
            Some(text) => {
              let nf = { text, kind: new_kind, }
              if nf != f {
                formulas.push((t, nf, f.text))
              }
            }
            None => {
              failure = Some(UnreadableFormula(place(), f.text))
              return
            }
          }
          if t != at {
            moved.push(t)
          }
        }
        (Some(_), None) => ()
      }
      // 行の編集では行のセルを丸ごと動かすので、列の編集と帯の編集のときだけ並べ直す
      match to {
        Some(t) if moves && band => place_cell(t, cell)
        Some(t) if moves && !by_rows => cells.set(t.col, cell)
        _ => ()
      }
    }
    if moves && row_to is Some(r) {
      rows.push(
        (r, if by_rows && !band { data } else { { info: data.info, cells, } }),
      )
    }
  })
  if failure is Some(e) {
    raise EditRefused(e)
  }
  if band {
    band_copy_styles(edit, placed, self.blanks)
    // 行の情報は元の行に残し、置き直したセルを行ごとに入れる
    for i in 0..<rows.length() {
      let (r, data) = rows[i]
      if placed.get(r) is Some(cs) {
        rows[i] = (r, { info: data.info, cells: cs, })
        placed.remove(r)
      }
    }
    placed.each((r, cs) => rows.push((r, { info: None, cells: cs, })))
    rows.sort_by_key(p => p.0)
  }
  // 挿入した行か列に、手前（at が 0 なら、動いた後の次）の書式を写す。値と式は写さない
  let columns = if moves && !by_rows && !band {
    Some(edit_columns(self.columns, edit))
  } else {
    None
  }
  if moves && !band && edit is Insert(at~, count~, ..) {
    let from = if at > 0 { Some(at - 1) } else { edit.index(0) }
    match (from, by_rows) {
      (None, _) => ()
      (Some(src_row), true) => {
        let source = rows.search_by(p => p.0 == src_row).map(i => rows[i].1)
        if source is Some(src) {
          let styled = src.cells
            .iter(self.blanks)
            .filter(p => p.1.style != 0)
            .collect()
          if src.info is Some(_) || !styled.is_empty() {
            for k in 0..<count {
              let row = at + k
              guard row < MAX_ROWS else { break }
              let cells = RowCells::new()
              for p in styled {
                cells.set(p.0, self.blanks.get(p.1.style))
              }
              // 隠すとグループの畳みの印は写さない（見出しの行の印で、入れた行には付かない）
              let info = src.info.map(i => {
                ..i,
                hidden: false,
                collapsed: false,
              })
              rows.push((row, { info, cells, }))
            }
          }
        }
        rows.sort_by_key(p => p.0)
      }
      (Some(src_col), false) =>
        for p in rows {
          if p.1.cells.get(src_col, self.blanks) is Some(c) && c.style != 0 {
            for k in 0..<count {
              let col = at + k
              guard col < MAX_COLS else { break }
              p.1.cells.set(col, self.blanks.get(c.style))
            }
          }
        }
    }
  }
  // 条件付き書式と入力規則の式は、範囲の左上に書いたものとして読む
  let rule = (
    text : String,
    origin : CellRef,
    ranges : Array[Range],
    what : String,
  ) => {
    guard moves else {
      return rewrite_with(
        rewrite,
        text,
        self.name,
        0,
        0,
        "\{self.name} の\{what}",
      )
    }
    // 新しい左上のセルが、編集の前にいた場所。そこから見た式に直してからずらす
    let new_origin = top_left(ranges)
    let before = edit.cell_before(new_origin).unwrap_or(new_origin)
    rewrite_with(
      rewrite,
      text,
      self.name,
      before.row - origin.row,
      before.col - origin.col,
      "\{self.name} の\{what}",
    )
  }
  let cfs : Array[ConditionalFormat] = []
  for cf in self.conditional_formats {
    let ranges = if moves { edit.ranges(cf.ranges) } else { cf.ranges }
    if ranges.is_empty() {
      continue
    }
    let rules = []
    for r in cf.rules {
      let kind = r.kind.map_formulas(t => {
        rule(t, cf.origin(), ranges, "条件付き書式")
      })
      rules.push({ ..r, kind, })
    }
    cfs.push({ ranges, rules, })
  }
  let dvs : Array[DataValidation] = []
  for dv in self.validations {
    let ranges = if moves { edit.ranges(dv.ranges) } else { dv.ranges }
    if ranges.is_empty() {
      continue
    }
    let f = (t : String) => rule(t, dv.origin(), ranges, "入力規則")
    let kind = dv.kind.map_formulas(f)
    dvs.push({ ..dv, ranges, kind, })
  }
  if moves {
    for m in self.merges {
      if edit.cuts(m) {
        raise EditRefused(SplitsMerge(self.name, m))
      }
    }
    // オートフィルターは、帯の編集が範囲のどこかを動かすなら断る（すっぽり入っても断る）。行の隠れ（絞り込みの結果）は
    // 帯の編集で動かないので、範囲だけが動くと隠れた行とセルが食い違う。Excel も、フィルター範囲のセルをずらすセルの挿入と
    // 削除を断る（文言は「フィルター範囲…のセルを移動しようとしている」。FIXME: 実機で確かめていない）
    if self.auto_filter is Some(af) &&
      edit.across() is Band(..) &&
      edit.below().overlaps(af.range) {
      raise EditRefused(SplitsFilter(self.name, af.range))
    }
  }
  let merges = if moves {
    self.merges.filter_map(m => {
      match edit.range(m) {
        Some(r) if r.start != r.end => Some(r)
        _ => None
      }
    })
  } else {
    self.merges.copy()
  }
  let freeze = match (self.freeze, moves && !band) {
    (Some(fz), true) => {
      // 固定した行か列の数は、固定した所の中に入れるか消すと増えるか減る
      let frozen = (n : Int32) => {
        if n > 0 {
          match edit.span(0, n - 1) {
            Some((_, last)) => last + 1
            None => 0
          }
        } else {
          0
        }
      }
      let fz = if by_rows {
        { ..fz, rows: frozen(fz.rows), }
      } else {
        { ..fz, cols: frozen(fz.cols), }
      }
      if fz.rows == 0 && fz.cols == 0 {
        None
      } else {
        Some(fz)
      }
    }
    (f, _) => f
  }
  let auto_filter = match (self.auto_filter, moves) {
    (Some(af), true) => af.after_edit(edit)
    (af, _) => af
  }
  // 表は編集したシートのものだけを動かす。計算列と集計の式は、ほかのシートの編集でもセルの式と同じく書き換える
  // （ほかのシートを指す参照と、シートの名前の変更）。式のシートを home、ずれ 0 で書き換える
  let tables = self.tables.map(t => {
    let x = if moves {
      match t.after_edit(edit) {
        Ok(x) => x
        Err(why) => raise EditRefused(InvalidTable(t.name, why))
      }
    } else {
      t
    }
    let write = (text : String, drow : Int32, what : String) => {
      rewrite_with(
        table_rewrite(t),
        text,
        self.name,
        drow,
        0,
        "表 \{t.name} の\{what}",
      )
    }
    let calculated = (text : String) => {
      match t.calculated_base(x, edit, moves) {
        // 新しい最初のデータの行が、編集の前にあった行。そこから見た式に直してからずらす（条件付き書式の式と同じ）
        Before(drow) => write(text, drow, "計算列の式")
        // 新しい最初のデータの行が足した行。元の最初のデータの行の式として動かし、足した行へ写す
        Inserted(back) => {
          guard shift is Some(sh) else {
            raise EditRefused(
              InvalidTable(
                t.name,
                "inserting at the first data row of the table \{t.name} with a calculated column is not supported",
              ),
            )
          }
          match sh(write(text, 0, "計算列の式"), back, 0) {
            Some(f) => f
            None =>
              raise EditRefused(
                UnreadableFormula("表 \{t.name} の計算列の式", text),
              )
          }
        }
      }
    }
    let columns = x.columns.map(c => {
      ..c,
      calculated: c.calculated.map(calculated),
      totals_formula: c.totals_formula.map(f => write(f, 0, "集計の式")),
    })
    { ..x, columns, }
  })
  {
    moves,
    rows,
    formulas,
    moved,
    shifted: if moves {
      Some(edit.below())
    } else {
      None
    },
    columns,
    merges,
    freeze,
    auto_filter,
    tables,
    conditional_formats: cfs,
    validations: dvs,
  }
}

///|
/// 帯の挿入で足したセルに、手前のセル（下へずらすなら上、右へずらすなら左。at が 0 なら、動いた後の次のセル）の
/// 書式の番号を写す。値と式は写さない。行の情報と列の情報は写さない（帯の外の行と列も持つため）。
/// placed は置き直した後のセル（行の番号から）。
fn band_copy_styles(
  edit : LineEdit,
  placed : Map[Int32, RowCells],
  blanks : Blanks,
) -> Unit {
  guard edit is Insert(at~, count~, across=Band(first~, last~), ..) else {
    return
  }
  guard (if at > 0 { Some(at - 1) } else { edit.index(0) }) is Some(from) else {
    return
  }
  let styled : Array[(CellRef, Int32)] = []
  match edit.axis() {
    Rows =>
      if placed.get(from) is Some(cs) {
        for p in cs.iter(blanks) {
          if p.0 >= first && p.0 <= last && p.1.style != 0 {
            styled.push(({ row: from, col: p.0, }, p.1.style))
          }
        }
      }
    Cols =>
      placed.each((r, cs) => {
        if r >= first &&
          r <= last &&
          cs.get(from, blanks) is Some(c) &&
          c.style != 0 {
          styled.push(({ row: r, col: from, }, c.style))
        }
      })
  }
  for p in styled {
    for k in 0..<count {
      let i = at + k
      guard i < edit.limit() else { break }
      let t = edit.with_pos(p.0, i)
      match placed.get(t.row) {
        Some(cs) => cs.set(t.col, blanks.get(p.1))
        None => {
          let cs = RowCells::new()
          cs.set(t.col, blanks.get(p.1))
          placed[t.row] = cs
        }
      }
    }
  }
}

///|
/// 列の情報に列の編集を当てる（column_spans の決まりで）。
fn edit_columns(
  columns : Array[ColumnInfo],
  edit : LineEdit,
) -> Array[ColumnInfo] {
  column_spans(columns.map(c => (c.min, c.max)), edit).map(s => {
    let c = columns[s.source]
    if s.copied {
      { ..c, min: s.min, max: s.max, hidden: false, collapsed: false, }
    } else {
      { ..c, min: s.min, max: s.max, }
    }
  })
}

///|
/// 列の情報の 1 つの範囲が、列の編集の後にどうなるか。source は元の並びの位置。
/// copied は、挿入した列に写した情報（元の source の情報から、隠すとグループの畳みの印を外して使う）。
#derive(Eq, Debug)
pub(all) struct ColumnSpan {
  source : Int32
  min : Int32
  max : Int32
  copied : Bool
}

///|
/// 列の情報の範囲の並び（min と max、両端を含む、0 から数える）に列の編集を当てる。min の順に返す。
/// 範囲は伸び縮みし、全部消えたものは落とす。挿入した列には、手前の列（at が 0 なら、動いた後の次の列）の
/// 情報を写す（Excel の挿入の既定）。手前の列の範囲が伸びて足した列を覆うときは写さない。
/// モデル（Sheet）と xlsx の `<cols>` の書き戻しが、同じ決まりで動かすためにここに置く。
pub fn column_spans(
  spans : Array[(Int32, Int32)],
  edit : LineEdit,
) -> Array[ColumnSpan] {
  let out : Array[ColumnSpan] = []
  for i, c in spans {
    if edit.span(c.0, c.1) is Some((min, max)) {
      out.push({ source: i, min, max, copied: false, })
    }
  }
  if edit is Insert(at~, count~, ..) {
    // spans は編集の前の番地。手前の列は at - 1、at が 0 なら元の列 0（動いた後の次の列）
    let col = if at > 0 { at - 1 } else { 0 }
    let source = spans.search_by(c => c.0 <= col && col <= c.1)
    let last = @cmp.minimum(at + count, MAX_COLS) - 1
    let covered = out.iter().any(c => c.min <= at && last <= c.max)
    if source is Some(i) && !covered && at <= last {
      out.push({ source: i, min: at, max: last, copied: true, })
    }
  }
  out.sort_by_key(c => c.min)
  out
}

///|
/// 範囲の並びの左上（行が最も上、その中で列が最も左）。条件付き書式と入力規則の式の基準のセル（origin）。
/// 根拠: 能力の確かめのブックの入力規則は sqref の範囲が 2 つで、2 つ目の範囲（並びの左上）を基準に式を書いていた
/// （2026-12-06）。FIXME: Microsoft の文書で確かめていない。左上が行と列で別の範囲にあるとき（B5 と A7）の決め方も同じ
fn top_left(ranges : Array[Range]) -> CellRef {
  let mut best = ranges[0].start
  for r in ranges {
    if r.start.row < best.row ||
      (r.start.row == best.row && r.start.col < best.col) {
      best = r.start
    }
  }
  best
}

///|
/// FIXME: 動く行のセルを 1 つずつ写すので、実際のブック（437k セルの大半が書式だけのセル、1 行の挿入）で
/// セルと行の移動に約 58ms かかる（2026-12-06 に測った。PM と確認して今はやらない）。行の番号をキーにせず、
/// 行を動かすときにセルを写さない持ち方にすれば、40〜50ms 減る見込み
fn Sheet::commit_line_edit(
  self : Sheet,
  plan : SheetPlan,
  report : LineEditReport,
) -> Unit {
  if plan.moves {
    self.rows.clear()
    for p in plan.rows {
      self.rows.set(p.0, p.1)
    }
  }
  for p in plan.formulas {
    let (at, f, _) = p
    if self.get(at) is Some(c) {
      self.set(at, c.with_formula(Some(f))) |> ignore
    }
    report.rewritten.push((self.name, at))
  }
  for at in plan.moved {
    report.moved.push((self.name, at))
  }
  if plan.shifted is Some(r) {
    report.shifted.push((self.name, r))
  }
  if plan.columns is Some(cs) {
    self.columns.clear()
    self.columns.append(cs)
  }
  self.merges.clear()
  self.merges.append(plan.merges)
  self.freeze = plan.freeze
  self.auto_filter = plan.auto_filter
  self.set_tables_after_edit(plan.tables)
  self.conditional_formats.clear()
  self.conditional_formats.append(plan.conditional_formats)
  self.validations.clear()
  self.validations.append(plan.validations)
}

///|
/// ブックに属さないシート（xlsx の書き戻しが読み直した、開いたときのシート）に、行の編集を当てる。
/// edited は行を動かすシートの名前。このシートでなければ、式の参照だけをずらす。
pub fn Sheet::apply_line_edit(
  self : Sheet,
  edited : String,
  edit : LineEdit,
  rewrite : FormulaRewrite,
  shift? : FormulaShift,
) -> Result[Unit, ModelError] {
  let plan = self.plan_line_edit(edited, edit, rewrite, shift?) catch {
    EditRefused(e) => return Err(e)
  }
  self.commit_line_edit(plan, { rewritten: [], moved: [], shifted: [], })
  Ok(())
}
