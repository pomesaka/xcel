///|
/// 書き込みの口の返事の型（SetReply、MoveReply など）が、of_json で欄を読むのに共有する関数。
/// どれも、読めなければ欄の名前を添えた Err を返す（もっともらしい既定の値で埋めない）。

///|
/// 欄の並び key を each で読む。欄が無ければ空。
fn[T] list_of(
  o : Map[String, Json],
  key : String,
  each : (Json) -> Result[T, String],
) -> Result[Array[T], String] {
  match o.get(key) {
    None => Ok([])
    Some(Array(list)) => {
      let out : Array[T] = []
      for j in list {
        match each(j) {
          Ok(x) => out.push(x)
          Err(m) => return Err(m)
        }
      }
      Ok(out)
    }
    Some(_) => Err("\{key} が並びでない")
  }
}

///|
/// 欄 key の整数を読む。
fn reply_int(o : Map[String, Json], key : String) -> Result[Int32, String] {
  match o.get(key) {
    Some(Number(n, ..)) => Ok(n.to_int())
    _ => Err("\{key} が数でない")
  }
}

///|
/// 欄 key の文字を読む。
fn reply_text(o : Map[String, Json], key : String) -> Result[String, String] {
  match o.get(key) {
    Some(String(s)) => Ok(s)
    _ => Err("\{key} が文字でない")
  }
}

///|
/// 文字の並び（コメントの id、シートの名前）の 1 項目を読む関数。key はエラーの文に出す欄の名前。
fn id_of_json(key : String) -> (Json) -> Result[String, String] {
  j => {
    match j {
      String(s) => Ok(s)
      _ => Err("\{key} の項目が文字でない")
    }
  }
}

///|
/// o の key の並びを f で読む。list_of と違い、欄が無ければ空でなく失敗にする（無いと、シートや隠れや結合の無いブックと取り違える）。
fn[T] required_list(
  o : Map[String, Json],
  key : String,
  f : (Json) -> Result[T, String],
) -> Result[Array[T], String] {
  guard o.get(key) is Some(Array(_)) else {
    return Err("\{key} が並びでない")
  }
  list_of(o, key, f)
}
