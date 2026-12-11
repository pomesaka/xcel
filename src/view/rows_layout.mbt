///|
/// 番地の並びの版。version は最後に番地のずれる編集（行と列の編集、範囲の移動、並べ替え、シートの編集）をした版、
/// same は番地が今と同じ並びだった、番地のずれる編集の版（起動したときの並びは 0）。サーバーは Edits に持って書き込みの
/// base を受けるかを決め、画面は event から写して元に戻すの歩を送れるかを決める。どちらも fits だけで比べる。
/// 返事と event では、version は版の欄、same は same_rows の欄に載る（put_same と read_event。欄の名前はこの 2 つだけが書く）。
#derive(Eq, Debug)
pub(all) struct RowsLayout {
  version : Int32
  same : Array[Int32]
}

///|
/// 起動したときの並び。
pub fn RowsLayout::start() -> RowsLayout {
  { version: 0, same: [0], }
}

///|
/// 番地のずれる編集の版 at の並びが、今の並びと同じか。at が最後の番地のずれる編集より後か、same にあれば同じ。
/// at には、番地のずれる編集の版を渡す（サーバーは書き込みの base を、その base 以下で最後の番地のずれる編集の版へ
/// 引き直してから渡す。画面の歩の並びの版は、初めから番地のずれる編集の版）。
pub fn RowsLayout::fits(self : RowsLayout, at : Int32) -> Bool {
  at >= self.version || self.same.contains(at)
}

///|
/// 番地のずれる編集の返事（と event）に same_rows の欄を書く。版の欄は、返事を組む側が書く（その編集の版で、version と同じ）。
pub fn RowsLayout::put_same(self : RowsLayout, o : Map[String, Json]) -> Unit {
  o["same_rows"] = Json::array(self.same.map(v => Json::number(v.to_double())))
}

///|
/// 番地のずれる編集の返事から、版と same_rows の欄を読む。版が無ければ None、same_rows が無いか配列でなければ
/// 組の 2 つめが None（版を上げなかった返事）。event は Change::of_json が same_rows の無いものを断る。
pub fn RowsLayout::read_event(j : Json) -> (Int32, Array[Int32]?)? {
  guard j is Object(o) && o.get("version") is Some(Number(v, ..)) else {
    return None
  }
  let same = match o.get("same_rows") {
    Some(Array(list)) =>
      Some(
        list.filter_map(x => {
          if x is Number(n, ..) {
            Some(n.to_int())
          } else {
            None
          }
        }),
      )
    _ => None
  }
  Some((v.to_int(), same))
}
