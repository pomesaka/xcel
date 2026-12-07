///|
/// POST /api/sort の本文。画面、CLI、サーバーが、ここの関数で作って読む。
/// 本文の JSON は 2 つの形のどちらか。
/// - 鍵で並べる: {"sheet", "range": "A1:D20", "keys": [{"col": "B", "order": "asc"|"desc"}], "header"?: false,
///   "case_sensitive"?: false, "client"?, "base"?}。header が真なら range の 1 行目を並べない
/// - 並びを当てる（元に戻すとやり直し）: {"sheet", "range", "rows": [並べ替えの前の行（1 から）...], "restore"?, "client"?, "base"?}。
///   rows[i] は range の i 番目の行に来る行。restore は並べた後に同じ版で書くセル（POST /api/move と同じ形）
/// FIXME: サーバーは本文の client を読まない（書き手は x-xcel-client のヘッダーで決める）。cmd/xcel-serve/main.mbt の FIXME で消す
#derive(Eq, Debug)
pub(all) struct SortBody {
  sheet : String
  range : @core.Range
  how : SortHow
  restore : Array[(String, CellWrite)]
  client : String
  base : Int32?
  /// 元に戻す本文なら、元に戻す並べ替えの版（その並べ替えの返事の version）。サーバーは、その並べ替えで控えた
  /// 変更の記録を書き戻す。元に戻す本文は返事の undo にサーバーが付ける
  undoes : Int32?
}

///|
/// 並べ方。
#derive(Eq, Debug)
pub(all) enum SortHow {
  /// 鍵で並べる。鍵の列はシートの列（0 から）
  Keys(keys~ : Array[@core.SortKey], header~ : Bool, case_sensitive~ : Bool)
  /// 並びを当てる。0 から数えたシートの行（@core.RowOrder の rows）
  Rows(Array[Int32])
}

///|
pub fn SortBody::to_json(self : SortBody) -> Json {
  let o : Map[String, Json] = Map([])
  o["sheet"] = Json::string(self.sheet)
  o["range"] = Json::string(self.range.to_a1())
  match self.how {
    Keys(keys~, header~, case_sensitive~) => {
      o["keys"] = Json::array(
        keys.map(k => {
          "col": Json::string(@core.col_to_letters(k.col)),
          "order": Json::string(if k.descending { "desc" } else { "asc" }),
        }),
      )
      if header {
        o["header"] = Json::boolean(true)
      }
      if case_sensitive {
        o["case_sensitive"] = Json::boolean(true)
      }
    }
    Rows(rows) =>
      o["rows"] = Json::array(rows.map(r => Json::number((r + 1).to_double())))
  }
  if !self.restore.is_empty() {
    o["restore"] = restore_to_json(self.restore)
  }
  if self.client != "" {
    o["client"] = Json::string(self.client)
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  if self.undoes is Some(v) {
    o["undoes"] = Json::number(v.to_double())
  }
  Json::object(o)
}

///|
/// 本文を読む。番地の形、鍵の数と列（@core.SortSpec::check）、rows が範囲の行の置換かまでを確かめる
/// （シートの有無と、並べられるかはサーバーが見る）。
pub fn parse_sort_body(j : Json) -> Result[SortBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet に並べる範囲のあるシートの名前を書く")
  }
  // 番地は Excel と同じく小文字でも受ける
  guard o.get("range") is Some(String(r)) &&
    @core.Range::parse(r.to_upper()) is Some(range) else {
    return Err("range に並べる範囲（A1:D20 など）を書く")
  }
  let flag = (key : String) => {
    match o.get(key) {
      None | Some(Null) | Some(False) => Ok(false)
      Some(True) => Ok(true)
      Some(_) => Err("\{key} は true か false")
    }
  }
  let how : SortHow = match (o.get("keys"), o.get("rows")) {
    (Some(_), Some(_)) =>
      return Err("keys と rows はどちらか 1 つを書く")
    (Some(Array(items)), None) => {
      let keys : Array[@core.SortKey] = []
      for item in items {
        guard item is Object(k) &&
          k.get("col") is Some(String(c)) &&
          @core.letters_to_col(c.to_upper()) is Some(col) else {
          return Err(
            "keys の項目は {\"col\": \"B\", \"order\": \"asc\" か \"desc\"}",
          )
        }
        let descending = match k.get("order") {
          None | Some(Null) | Some(String("asc")) => false
          Some(String("desc")) => true
          Some(_) => return Err("keys の order は \"asc\" か \"desc\"")
        }
        keys.push({ col, descending, })
      }
      let header = match flag("header") {
        Ok(b) => b
        Err(m) => return Err(m)
      }
      let case_sensitive = match flag("case_sensitive") {
        Ok(b) => b
        Err(m) => return Err(m)
      }
      let spec : @core.SortSpec = { sheet, range, keys, case_sensitive, }
      if spec.check() is Err(m) {
        return Err(m)
      }
      Keys(keys~, header~, case_sensitive~)
    }
    (None, Some(Array(items))) => {
      // 並びを当てる本文は鍵の指定を使わない。付いていたら、鍵で並べたつもりの書き間違いとして断る
      for key in ["header", "case_sensitive"] {
        if o.get(key) is Some(v) && !(v is Null) {
          return Err(
            "\{key} は keys（鍵で並べる）と一緒にだけ書く",
          )
        }
      }
      let rows : Array[Int32] = []
      for item in items {
        guard item is Number(n, ..) && n == n.floor() && n >= 1.0 else {
          return Err("rows は 1 から数えた行の番号の配列")
        }
        rows.push(n.to_int() - 1)
      }
      let order : @core.RowOrder = { sheet, range, rows, }
      if order.check() is Err(_) {
        return Err(
          "rows は \{range.to_a1()} の行を 1 つずつ全部並べたもの（\{range.end.row - range.start.row + 1} 個）",
        )
      }
      Rows(rows)
    }
    (None, None) =>
      return Err(
        "keys（鍵で並べる）か rows（並びを当てる）を書く",
      )
    _ => return Err("keys と rows は配列で書く")
  }
  let restore = match parse_restore(o) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  // restore は元に戻す本文（rows）が付ける。鍵で並べた結果の番地は送る側に分からないので、鍵の本文では断る
  if how is Keys(..) && !restore.is_empty() {
    return Err(
      "restore は rows（並びを当てる）と一緒にだけ書く",
    )
  }
  let client = match o.get("client") {
    Some(String(c)) => c
    _ => ""
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  let undoes = match o.get("undoes") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "undoes") {
        Some(v) => Some(v)
        None =>
          return Err(
            "undoes に元に戻す並べ替えの版（0 以上の整数）を書く",
          )
      }
  }
  Ok({ sheet, range, how, restore, client, base, undoes, })
}
