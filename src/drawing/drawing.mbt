///|
/// シートの図（DrawingML の描画の部品 xl/drawings/drawingN.xml の中身）を、読むために写した値。
/// xcel は図を編集しないので、ブックのモデル（@core.Workbook）には入れない。xlsx の Book::drawing が、開いたときの部品と、
/// 記録した行とシートの編集から毎回作り、view が `xcel drawing` と `xcel sheets` の答えにする。
///
/// 座標は、どれもシートの左上からの EMU（914400 で 1 インチ）。図形の box とつなぎ線の端の at は同じ座標なので、
/// 結ばれていない線がどの図形に届くかは、at を box と見比べて決められる。
/// box は部品の xfrm の値で、xcel の行と列の編集では書き換えない（アンカーのセルだけが動く）。

///|
/// シートの図の全部。
#derive(Eq, Debug)
pub(all) struct SheetDrawing {
  /// 描画の部品の根の直下の図（アンカーごとに 1 つ）。部品の順
  items : Array[Item]
}

///|
/// 図 1 つ。グループの子もこの形で、子には anchor が無い。
#derive(Eq, Debug)
pub(all) struct Item {
  /// cNvPr の id。部品の中で図を指す番号で、つなぎ線の start と end の shape はこれを指す
  id : Int32?
  /// cNvPr の name
  name : String
  /// cNvPr の descr（代替の文字）。無ければ空
  descr : String
  /// 根の直下の図の、シートのセルへの置き方。グループの子は None
  anchor : Anchor?
  /// 回す前の位置と大きさ。xfrm が無いか、位置が決まらない（xfrm の無いグループか、回したか反転したグループの中）なら None
  box : Box?
  /// box の中心の周りの時計回りの回転（60000 分の 1 度。xfrm の rot）。回していなければ 0
  rot : Int32
  body : Body
}

///|
/// 図のセルへの置き方。番地は、記録した行と列の編集を当てた今の番地。
#derive(Eq, Debug)
pub(all) enum Anchor {
  /// 両端がセルと一緒に動く（twoCellAnchor）
  TwoCell(from~ : @core.CellRef, to~ : @core.CellRef)
  /// 左上だけがセルと一緒に動き、大きさを保つ（oneCellAnchor か、twoCellAnchor の editAs="oneCell"）。
  /// to は部品に書いてあるときだけ（oneCellAnchor は持たない。列の幅から推さない）
  OneCell(from~ : @core.CellRef, to~ : @core.CellRef?)
  /// セルに付かない（absoluteAnchor か、twoCellAnchor の editAs="absolute"）
  Absolute
}

///|
/// 位置と大きさ（EMU）。
#derive(Eq, Debug)
pub(all) struct Box {
  x : Int64
  y : Int64
  w : Int64
  h : Int64
}

///|
/// 図の種類ごとの中身。
#derive(Eq, Debug)
pub(all) enum Body {
  /// 図形（xdr:sp）。geom は prstGeom の名前（rect、roundRect など。自由な形の custGeom は None）。
  /// media は塗りが画像（spPr の blipFill）のときの、画像の部品の名前
  Shape(
    geom~ : String?,
    text~ : String,
    fill~ : Paint?,
    line~ : Paint?,
    media~ : String?,
  )
  /// つなぎ線（xdr:cxnSp）
  Connector(
    geom~ : String?,
    start~ : End,
    end~ : End,
    arrow~ : Arrow,
    line~ : Paint?,
  )
  /// 画像（xdr:pic）。media は画像の部品の名前。関係が外を指すか無ければ None
  Picture(media~ : String?)
  /// グループ（xdr:grpSp）。子の box は、グループの変換を当てたシートの座標
  Group(children~ : Array[Item])
  /// グラフ（graphicFrame の c:chart）。title はグラフの題の文字（題のセルを指すなら、部品に控えた値）
  Chart(title~ : String?)
  /// グラフでない graphicFrame（SmartArt など）。uri は graphicData の uri
  Graphic(uri~ : String)
}

///|
/// つなぎ線の端。shape と site は、線が結ばれた図形の id と、その図形の結び目の番号（stCxn か endCxn）。
/// 結ばれていない端は shape も site も None。at は端の点で、xfrm が無ければ None。
#derive(Eq, Debug)
pub(all) struct End {
  shape : Int32?
  site : Int32?
  at : (Int64, Int64)?
}

///|
/// つなぎ線の矢印の向き。DrawingML の headEnd は線の始点、tailEnd は終点に付く。
#derive(Eq, Debug)
pub(all) enum Arrow {
  NoArrow
  AtStart
  AtEnd
  Both
}

///|
/// 塗りか線の色。
#derive(Eq, Debug)
pub(all) enum Paint {
  /// 塗らない（noFill）
  NoPaint
  /// 単色。rgb は RRGGBB。scheme はテーマの色の名前（accent1 など）で、rgb はテーマから解いた色。
  /// テーマの色に明るさの変更（lumMod など）が付くか、テーマが読めなければ rgb は None
  Solid(rgb~ : String?, scheme~ : String?)
  /// 単色でない塗り（グラデーション、模様、画像）。kind は要素の局所名（gradFill など）
  Other(kind~ : String)
}

///|
/// sheets の答えに出す、図の種類ごとの数。グループの子も数える。
#derive(Eq, Debug)
pub(all) struct Counts {
  shapes : Int32
  connectors : Int32
  pictures : Int32
  groups : Int32
  charts : Int32
  other : Int32
}

///|
/// 図の種類ごとの数。
pub fn SheetDrawing::counts(self : SheetDrawing) -> Counts {
  let c = {
    shapes: 0,
    connectors: 0,
    pictures: 0,
    groups: 0,
    charts: 0,
    other: 0,
  }
  fn add(c : Counts, items : Array[Item]) -> Counts {
    items.fold(init=c, (c, i) => {
      match i.body {
        Shape(..) => { ..c, shapes: c.shapes + 1, }
        Connector(..) => { ..c, connectors: c.connectors + 1, }
        Picture(..) => { ..c, pictures: c.pictures + 1, }
        Group(children~) => add({ ..c, groups: c.groups + 1, }, children)
        Chart(..) => { ..c, charts: c.charts + 1, }
        Graphic(..) => { ..c, other: c.other + 1, }
      }
    })
  }

  add(c, self.items)
}

///|
/// 図が使う画像の部品の名前（重ねず、出てきた順）。
pub fn SheetDrawing::media(self : SheetDrawing) -> Array[String] {
  let out : Array[String] = []
  fn walk(items : Array[Item], out : Array[String]) -> Unit {
    for i in items {
      match i.body {
        Shape(media=Some(m), ..) | Picture(media=Some(m)) =>
          if !out.contains(m) {
            out.push(m)
          }
        Group(children~) => walk(children, out)
        _ => ()
      }
    }
  }

  walk(self.items, out)
  out
}

///|
/// グループの子の box を、グループの外の座標にする。group はグループの xfrm の off と ext、space は chOff と chExt
/// （子の xfrm を書く座標）。space の幅か高さが 0 なら、倍率が決まらないので None（1 倍と決めると正しそうな誤った位置になる）。
/// 割り切れない座標は一番近い整数に丸める。
/// FIXME: グループの xfrm の rot と flip を子に当てる
pub fn Box::in_group(self : Box, group~ : Box, space~ : Box) -> Box? {
  guard space.w != 0L && space.h != 0L else { return None }
  let scale = (v : Int64, to : Int64, from : Int64) => {
    (v.to_double() * to.to_double() / from.to_double()).round().to_int64()
  }
  Some({
    x: group.x + scale(self.x - space.x, group.w, space.w),
    y: group.y + scale(self.y - space.y, group.h, space.h),
    w: scale(self.w, group.w, space.w),
    h: scale(self.h, group.h, space.h),
  })
}

///|
/// 線の始点と終点。線は box の左上から右下へ引いたもので、flip_h と flip_v はその軸の端を入れ替え、rot は
/// 60000 分の 1 度の時計回りの回転（box の中心の周り。DrawingML の a:xfrm の flipH、flipV、rot）。
/// 回して割り切れない座標は一番近い整数に丸める。
pub fn Box::ends(
  self : Box,
  flip_h~ : Bool,
  flip_v~ : Bool,
  rot~ : Int32,
) -> ((Int64, Int64), (Int64, Int64)) {
  let (x0, x1) = if flip_h {
    (self.x + self.w, self.x)
  } else {
    (self.x, self.x + self.w)
  }
  let (y0, y1) = if flip_v {
    (self.y + self.h, self.y)
  } else {
    (self.y, self.y + self.h)
  }
  if rot % 21600000 == 0 {
    return ((x0, y0), (x1, y1))
  }
  // 中心は 2 倍で持って、半端を丸めずに回す
  let cx = (self.x * 2L + self.w).to_double() / 2.0
  let cy = (self.y * 2L + self.h).to_double() / 2.0
  let t = rot.to_double() / 60000.0 * @math.PI / 180.0
  let (c, s) = (@math.cos(t), @math.sin(t))
  // y が下へ増える座標なので、この式で時計回りになる
  let turn = (x : Int64, y : Int64) => {
    let dx = x.to_double() - cx
    let dy = y.to_double() - cy
    (
      (cx + dx * c - dy * s).round().to_int64(),
      (cy + dx * s + dy * c).round().to_int64(),
    )
  }
  (turn(x0, y0), turn(x1, y1))
}
