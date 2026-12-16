///|
/// xcel shot（シートの範囲を、画面と同じ描き方で PNG にする）の、サーバー、撮影のページ、CLI が共有する形。
/// 流れ: CLI が POST /api/shot で撮影の印を作る → CLI が headless の Chrome で撮影のページ（shot_page_path）を開く →
/// ページは印の id をトークンの代わりに使って形と塊を読み、範囲を描いて PNG か失敗の理由を POST /api/shot/done に送る →
/// CLI は GET /api/shot/result で受け取る。

///|
/// 撮影の口。
#derive(Eq, Debug)
pub(all) enum ShotOp {
  /// POST /api/shot。撮影の印を作る（トークンだけ）
  Start
  /// GET /api/shot/spec。撮影のページが、何を描くかを読む（印だけ）
  Spec
  /// POST /api/shot/done。撮影のページが PNG か失敗の理由を返す（印だけ。1 回で印は使えなくなる）
  Done
  /// GET /api/shot/result?id=。CLI が結果を受け取る（トークンだけ。待たずに今の状態を返す）
  Result
}

///|
/// 撮影のページの path。画面の HTML（/）と同じく口の外に置き、トークンを求めない（秘密を持たない）。
pub let shot_page_path : String = "/shot"

///|
/// 撮影のページの URL の # の後ろで、印の id を渡す名前（#t=…）。# の後ろはサーバーへ送られない。
pub let shot_hash_key : String = "t"

///|
/// 1 辺の上限（ピクセル）。Chrome の canvas の 1 辺の上限。
pub let shot_max_px : Int32 = 16384

///|
/// 範囲の外に足す余白（CSS ピクセル）。画面は行と列の境の線を、次の行と列の最初のピクセルに引き、太い線と二重線は
/// 境の前に 1、後ろに 2 ピクセルはみ出す（web の stroke_border）。余白が無いと、範囲の右と下の境の罫線が切れる。
pub let shot_pad_before : Int32 = 1

///|
pub let shot_pad_after : Int32 = 2

///|
/// 撮影の倍率の範囲（両端を含む）と既定。
pub let shot_min_scale : Int32 = 1

///|
pub let shot_max_scale : Int32 = 4

///|
pub let shot_default_scale : Int32 = 2

///|
/// POST /api/shot の本文。sheet を省くと先頭のシート、range を省くとシートの描く範囲。
#derive(Eq, Debug)
pub(all) struct ShotRequest {
  sheet : String?
  range : String?
  scale : Int32
}

///|
pub fn ShotRequest::to_json(self : ShotRequest) -> Json {
  let o : Map[String, Json] = { "scale": Json::number(self.scale.to_double()) }
  if self.sheet is Some(s) {
    o["sheet"] = Json::string(s)
  }
  if self.range is Some(r) {
    o["range"] = Json::string(r)
  }
  Json::object(o)
}

///|
pub fn ShotRequest::of_json(j : Json) -> Result[ShotRequest, String] {
  guard j is Object(o) else {
    return Err("本文がオブジェクトでない")
  }
  let scale = match reply_int(o, "scale") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let opt = fn(key : String) -> Result[String?, String] {
    match o.get(key) {
      None | Some(Null) => Ok(None)
      Some(String(s)) => Ok(Some(s))
      Some(_) => Err("\{key} が文字でない")
    }
  }
  let sheet = match opt("sheet") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let range = match opt("range") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  Ok({ sheet, range, scale, })
}

///|
/// 撮る中身。POST /api/shot の返事と、GET /api/shot/spec の返事。width と height は PNG のピクセル（CSS ピクセル × scale）。
#derive(Eq, Debug)
pub(all) struct ShotSpec {
  id : String
  sheet : String
  range : String
  width : Int32
  height : Int32
  scale : Int32
}

///|
pub fn ShotSpec::to_json(self : ShotSpec) -> Json {
  {
    "id": Json::string(self.id),
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range),
    "width": Json::number(self.width.to_double()),
    "height": Json::number(self.height.to_double()),
    "scale": Json::number(self.scale.to_double()),
  }
}

///|
pub fn ShotSpec::of_json(j : Json) -> Result[ShotSpec, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let text = fn(k) { reply_text(o, k) }
  let int = fn(k) { reply_int(o, k) }
  match
    (
      text("id"),
      text("sheet"),
      text("range"),
      int("width"),
      int("height"),
      int("scale"),
    ) {
    (Ok(id), Ok(sheet), Ok(range), Ok(width), Ok(height), Ok(scale)) =>
      Ok({ id, sheet, range, width, height, scale, })
    (Err(m), _, _, _, _, _)
    | (_, Err(m), _, _, _, _)
    | (_, _, Err(m), _, _, _)
    | (_, _, _, Err(m), _, _)
    | (_, _, _, _, Err(m), _)
    | (_, _, _, _, _, Err(m)) => Err(m)
  }
}

///|
/// 撮影のページが返す結果。POST /api/shot/done の本文。
#derive(Eq, Debug)
pub(all) enum ShotOutcome {
  /// 描いた PNG の base64
  Png(String)
  /// 読み込みか描画が失敗した理由
  Failed(String)
}

///|
pub fn ShotOutcome::to_json(self : ShotOutcome) -> Json {
  match self {
    Png(b) => { "png": Json::string(b) }
    Failed(m) => { "error": Json::string(m) }
  }
}

///|
pub fn ShotOutcome::of_json(j : Json) -> Result[ShotOutcome, String] {
  guard j is Object(o) else {
    return Err("本文がオブジェクトでない")
  }
  match (o.get("png"), o.get("error")) {
    (Some(String(b)), None) => Ok(Png(b))
    (None, Some(String(m))) => Ok(Failed(m))
    _ => Err("png か error の一方だけを文字で書く")
  }
}

///|
/// GET /api/shot/result の返事。
#derive(Eq, Debug)
pub(all) enum ShotPoll {
  /// 撮影のページがまだ返していない
  Pending
  /// 返した。受け取ったので印は消えた
  Finished(ShotOutcome)
  /// 印が無い（期限が過ぎた、知らない id、もう受け取った）
  Gone
}

///|
pub fn ShotPoll::to_json(self : ShotPoll) -> Json {
  match self {
    Pending => { "state": "pending" }
    Gone => { "state": "gone" }
    Finished(Png(b)) => { "state": "png", "png": Json::string(b) }
    Finished(Failed(m)) => { "state": "error", "error": Json::string(m) }
  }
}

///|
pub fn ShotPoll::of_json(j : Json) -> Result[ShotPoll, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  match reply_text(o, "state") {
    Ok("pending") => Ok(Pending)
    Ok("gone") => Ok(Gone)
    Ok("png") => reply_text(o, "png").map(b => Finished(Png(b)))
    Ok("error") => reply_text(o, "error").map(m => Finished(Failed(m)))
    Ok(s) => Err("state が知らない値: \{s}")
    Err(m) => Err(m)
  }
}

///|
/// シートの描く範囲（A1 から、値か書式を持つセルと結合の最後まで。固定した行と列があればそこまで広げる
/// （SheetShape の rows と cols））。空のシートは A1。
pub fn SheetShape::drawn_range(self : SheetShape) -> @core.Range {
  {
    start: { row: 0, col: 0, },
    end: {
      row: @cmp.maximum(self.rows, 1) - 1,
      col: @cmp.maximum(self.cols, 1) - 1,
    },
  }
}

///|
/// 撮る範囲と、PNG の (幅, 高さ)（範囲の CSS ピクセルに、境の罫線のための余白（shot_pad_before と shot_pad_after）を
/// 足して × scale）を決める。range を省くとシートの描く範囲。
/// 倍率が範囲の外、行か列がすべて隠れている、1 辺が shot_max_px を超えるときは Err（断る文）。範囲を省いて大きすぎたときは、
/// 次に --range を決められるよう、描く範囲の番地を文に入れる。サーバーの断りと撮影のページの canvas が、どちらもこれを通る。
pub fn shot_plan(
  shape : SheetShape,
  range : @core.Range?,
  scale : Int32,
) -> Result[(@core.Range, Int32, Int32), String] {
  if scale < shot_min_scale || scale > shot_max_scale {
    return Err(
      "--scale は \{shot_min_scale} から \{shot_max_scale} の整数で書く（\{scale}）",
    )
  }
  let r = range.unwrap_or(shape.drawn_range())
  let sum = fn(list : Array[Double], from : Int32, to : Int32) {
    let mut s = 0.0
    for i in from..<=to {
      s = s + list[i]
    }
    s
  }
  let w = sum(shape.col_px_list(r.end.col + 1), r.start.col, r.end.col)
  let h = sum(shape.row_px_list(r.end.row + 1), r.start.row, r.end.row)
  let pad = (shot_pad_before + shot_pad_after).to_double()
  let (width, height) = (
    ((w + pad) * scale.to_double()).round().to_int(),
    ((h + pad) * scale.to_double()).round().to_int(),
  )
  if w == 0.0 || h == 0.0 {
    return Err(
      "範囲 \{r.to_a1()} の行か列がすべて隠れていて、描くものが無い",
    )
  }
  if width > shot_max_px || height > shot_max_px {
    let size = "\{width}×\{height} ピクセル（上限は 1 辺 \{shot_max_px}）"
    return Err(
      match range {
        Some(_) =>
          "範囲 \{r.to_a1()} は \{size}になり、大きすぎる。狭い --range か小さい --scale で撮る"
        None =>
          "シートの描く範囲 \{r.to_a1()} は \{size}になり、大きすぎる。--range でその一部を撮るか、小さい --scale で撮る"
      },
    )
  }
  Ok((r, width, height))
}
