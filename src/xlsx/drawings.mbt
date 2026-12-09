///|
/// シートの図に当たる worksheet の直下の子の種類。開くときに、シートが図を持つか（@core.Sheet::has_drawings）を決めるのに使う。
/// ヘッダーとフッターの画像（legacyDrawingHF、drawingHF）はシートの上に出ないので入れない。
priv enum DrawingKind {
  /// `<drawing>`。グラフ、画像、図形を DrawingML の部品に置く
  Shapes
  /// `<legacyDrawing>`。VML の部品で、メモの箱とフォームのコントロール（ボタンなど）を置く
  Vml
  /// `<picture>`（シートの背景の画像）、`<oleObjects>`、`<controls>`。あれば図を持つ
  Present
}

///|
/// 子が図に当たれば、その種類。
fn WorksheetChild::drawing_kind(self : WorksheetChild) -> DrawingKind? {
  match self {
    Drawing => Some(Shapes)
    LegacyDrawing => Some(Vml)
    Picture | OleObjects | Controls => Some(Present)
    _ => None
  }
}

///|
/// 関係 rels のうち id が指す部品の名前と、BOM を外したバイト列。関係か部品が無いか、読めなければ None。
fn[P : PartSource] related_part(
  archive : P,
  rels : Array[Rel],
  id : String?,
) -> (String, BytesView)? {
  guard id is Some(id) && rels.search_by(r => r.id == id) is Some(i) else {
    return None
  }
  let target = rels[i].target
  let bytes = part_bytes(archive, target) catch { _ => None }
  bytes.map(b => (target, @xml.strip_bom(b).1))
}

///|
/// 関係 rels のうち id が指す DrawingML の図の部品に、アンカー（図、画像、グラフの置き場所）が 1 つでもあるか。
/// Excel は図を全部消した後も空の図の部品を残すことがあるので、部品があることだけでは決めない。
/// 関係か部品が無いか、文字として読めなければ None（呼ぶ側が、分からないときの向きを決める）。
fn[P : PartSource] drawing_anchored(
  archive : P,
  rels : Array[Rel],
  id : String?,
) -> Bool? {
  guard related_part(archive, rels, id) is Some((_, bytes)) else { return None }
  let text = @utf8.decode(bytes) catch { _ => return None }
  Some(
    text.contains("twoCellAnchor") ||
    text.contains("oneCellAnchor") ||
    text.contains("absoluteAnchor"),
  )
}

///|
/// 開くときに、シートの部品 part が図を持つか。refs は read_sheet が集めた、図に当たる子の種類と関係の id。
/// - `<drawing>` は、指す部品にアンカーがあれば持つ
/// - `<legacyDrawing>` は、VML にメモでない ClientData の図形（フォームのコントロール）があれば持つ。メモだけなら持たない
///   （メモはセルの note に読む）
/// - `<picture>`、`<oleObjects>`、`<controls>` は、あれば持つ
///
/// 関係か部品が無いか読めないときは、開くのを止めずに持つとする。図を持つシートを「空」と誤って言うより、空のシートを
/// 「空」と言わないほうが害が小さい（check の empty-sheet は、空のシートを消す提案になる）。
fn[P : PartSource] has_drawings(
  archive : P,
  part : String,
  refs : Array[(DrawingKind, String?)],
) -> Bool {
  if refs.is_empty() {
    return false
  }
  let rels = read_rels(archive, part) catch { _ => return true }
  refs
  .iter()
  .any(r => {
    match r {
      (Present, _) => true
      (Shapes, id) => drawing_anchored(archive, rels, id).unwrap_or(true)
      // vml_shapes は ClientData の無い v:shape を飛ばす。ClientData の無い VML の図形だけのシートは図を持たないと読む
      // （Excel がそういう VML を書くかは確かめていない）
      (Vml, id) =>
        match related_part(archive, rels, id) {
          Some((name, bytes)) =>
            vml_shapes(name, { bytes, }).iter().any(s => s.note is None) catch {
              _ => true
            }
          None => true
        }
    }
  })
}
