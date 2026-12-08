///|
/// 書くときの書式の決め方。plan_write だけが作る（外のパッケージでは読むだけ）。
#derive(Eq, Debug)
pub enum StylePlan {
  /// 今の書式のまま
  Keep
  /// 書式の表にある番号を当てる（元に戻すの style と、貼り付けの style_set）
  To(@core.StyleId)
  /// 今の書式に差分を当てる（打った形の表示の形式と、改行の折り返し。両方なら 1 つの差分にまとめる）
  Patch(@core.FormatPatch)
}

///|
/// 書くと決めたセル。中身は本文の entry と kind で、書式は style で決める。plan_write だけが作る。
#derive(Eq, Debug)
pub struct WritePlan {
  at : @core.CellRef
  entry : Entry
  kind : FormulaKindWrite?
  style : StylePlan
  /// 決めたときの今の書式の番号。style はこれに当てる
  old_style : Int32
  /// 書く前と式の種類が違う（元に戻すが種類だけの違う式を書き戻す）。書いた後に人から見た中身が同じでも、書いたとする
  rekinds : Bool
  /// 残す xlsx のメモ（Excel は内容のクリアでもメモを残す）
  note : @core.Note?
}

///|
/// 書くセルの書式の番号。Patch は styles に書式を足す（同じ書式があればそれを使う）。
pub fn WritePlan::resolve_style(
  self : WritePlan,
  styles : @core.StyleTable,
) -> Int32 {
  match self.style {
    Keep => self.old_style
    To(id) => id.value
    // 表示の形式は plan_write が読めることを確かめたので、断られたら誤り
    Patch(p) =>
      match styles.with_format(self.old_style, p) {
        Ok(id) => id.value
        Err(Unsupported(m) | Invalid(m)) =>
          abort(
            "plan_write が確かめた書式を with_format が断った: \{m}",
          )
      }
  }
}

///|
/// 書くセル。style は resolve_style で決めた番号。式は、kind が Normal なら普通の式、ほかは Excel 365 と同じく
/// 結果が配列なら範囲へこぼす式にする。
pub fn WritePlan::cell(self : WritePlan, style : Int32) -> @core.Cell {
  let cell : @core.Cell = match self.entry {
    // 元に戻すは、書く前の種類（kind）で書き戻す
    Formula(f) if self.kind is Some(Normal) =>
      @core.Cell::new(Empty, formula=@core.Formula::normal(f), style~)
    Formula(f) =>
      @core.Cell::new(Empty, formula=@core.Formula::spill(f, self.at), style~)
    Value(v) => @core.Cell::new(v, style~)
  }
  cell.with_note(self.note)
}

///|
/// セル 1 つへの書き込みを、今のセルと書式の表に照らした結果。
#derive(Eq, Debug)
pub(all) enum CellPlan {
  /// 中身も書式も式の種類も変わらない。書かず、版も上げない
  Same
  /// 書かない。返事の skipped の 1 件
  Skip(CellSkip)
  Write(WritePlan)
}

///|
/// 書くセルの今の状態。
pub(all) struct CellNow {
  /// シートのセル
  cell : @core.Cell?
  /// 人から見た今の中身（こぼれた値のセルは空）。expect と「変わらない」の比べに使う
  before : Entry
  /// セルを含む結合
  merge : @core.Range?
}

///|
/// セル 1 つへの書き込み w を、今の状態 now と書式の表 styles に照らして決める。書式の表は読むだけで書き換えない
/// （足すのは WritePlan::resolve_style）。上から順に当てる。
/// 1. expect が今の中身と違えば、書かない（NotExpected）
/// 2. 中身も書式も式の種類も変わらなければ Same
/// 3. 結合の左上でないセルには、値も式も書かない（人に見えない値になる）。空にするのは受ける（Merged）
/// 4. 配列数式の持ち主（左上）にも書かない。Entry は配列の範囲を持てず、書くと普通の式に変わる（範囲の一部は calc が断る）
/// 5. 書式: 打った形の表示の形式（Typed）は、組み込みにも numFmts にも無ければ断り、形式が標準のセルにだけ当てる。
///    元に戻す書式（Restore）は、今の書式が style_expect でなければ戻さない（後の書き込みが勝つ）。番号（Restore、Set）は表に無ければ断る
/// 6. 改行のある文字には、折り返しを当てる（⌥Enter で入れた改行が格子に見えるように）。書式を戻す書き込み（Restore、Set）では当てない
/// can_add_formats が偽（styles.xml の無いブック）なら、5 の形式と 6 の折り返しを当てず、値だけを書く。
/// FIXME: Excel が Alt+Enter のセルに折り返しを当てることは、Microsoft の文書で確かめていない
pub fn plan_write(
  w : CellWrite,
  now : CellNow,
  styles : @core.StyleTable,
  can_add_formats~ : Bool,
) -> CellPlan {
  let before = now.before
  let skip = (why : SkipReason) => Skip({ at: w.at, now: before, why, })
  if w.expect is Some(e) && e != before {
    return skip(Changed)
  }
  let old = match now.cell {
    Some(c) => c.style
    None => 0
  }
  // 書式の番号を当てる書き込み（貼り付けの style_set と、範囲の移動の元に戻すが書式だけのセルを戻す style）は、
  // 値が同じでも書式が違えば書く
  let restyles = match w.style {
    Some(Set(n)) | Some(Restore(to=n, ..)) => n != old
    _ => false
  }
  // 元に戻すが種類だけの違う式を書き戻すときも書く（綴りが同じでも、ファイルに書く式が変わる）
  let rekinds = w.kind is Some(k) && kind_write_of_cell(now.cell) != Some(k)
  if w.entry == before && !restyles && !rekinds {
    return Same
  }
  if now.merge is Some(m) && m.start != w.at && w.entry != Value(Empty) {
    return skip(Merged(merge=m))
  }
  if now.cell is Some({ formula: Some({ kind: Array(_), .. }), .. }) {
    return skip(InArray(owner=w.at))
  }
  let num_fmt : @core.NumFmtSpec? = match w.style {
    Some(Typed(spec)) =>
      match styles.check_num_fmt(spec) {
        // 組み込みにも numFmts にも無い番号は、書くと Excel が修復を求めうるので断る
        Err(Unsupported(m) | Invalid(m)) =>
          return skip(Rejected(message="num_fmt: \{m}"))
        Ok(_) if can_add_formats && styles.is_general(old) => Some(spec)
        Ok(_) => None
      }
    _ => None
  }
  let to = match w.style {
    Some(Restore(expect~, ..)) if expect != old =>
      return skip(StyleChanged(style_now=old))
    Some(Restore(to=n, ..)) =>
      match styles.checked(n) {
        Some(id) => Some(id)
        None =>
          return skip(Rejected(message="style \{n} が書式の表に無い"))
      }
    Some(Set(n)) =>
      match styles.checked(n) {
        Some(id) => Some(id)
        None =>
          return skip(
            Rejected(message="style_set \{n} が書式の表に無い"),
          )
      }
    Some(Typed(_)) | None => None
  }
  let wrap = match (w.entry, w.style) {
    (Value(Text(t)), None | Some(Typed(_))) if t.contains("\n") &&
      can_add_formats &&
      !styles.wraps(old) => Some(true)
    _ => None
  }
  let style : StylePlan = match (to, num_fmt, wrap) {
    (Some(id), _, _) => To(id)
    (None, None, None) => Keep
    (None, _, _) => Patch({ ..@core.FormatPatch::none(), num_fmt, wrap, })
  }
  let note = match now.cell {
    Some(c) => c.note
    None => None
  }
  Write({
    at: w.at,
    entry: w.entry,
    kind: w.kind,
    style,
    old_style: old,
    rekinds,
    note,
  })
}
