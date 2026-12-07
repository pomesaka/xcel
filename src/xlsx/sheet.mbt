///|
/// 共有の式（`<f t="shared" si="…">`）の1つの組。基準のセルが式の文字を持ち、ほかのセルは si だけを持つ。
/// ほかのセルの式は、基準の式を、基準のセルからそのセルまでずらして作る（展開は src/formula の関数でする）。
#derive(Eq, Debug)
pub(all) struct SharedFormula {
  si : Int32
  /// 式の文字を持つセル
  anchor : @core.CellRef
  /// `ref` 属性。組が掛かる範囲
  range : @core.Range?
  /// `=` を付けない、基準のセルの式
  formula : String
}

///|
/// 1枚のシートの共有の式。セルから組の番号を引く。
priv struct SharedFormulas {
  groups : Map[Int32, SharedFormula]
  members : Map[@core.CellRef, Int32]
}

///|
/// 読んでいるセル。`<c>` の開始で作り、`</c>` でシートに置く。
priv struct CellState {
  at : @core.CellRef
  style : Int32
  kind : String
  /// `cm` が metadata.xml の動的配列の印（XLDAPR）を指す。t="array" の式なら、こぼれる式
  dynamic : Bool
  /// `vm` が指すエラーのリッチな値のエラー。`<v>` の #VALUE! の代わりに読む
  rich_error : @core.ErrorValue?
  value : StringBuilder
  /// inlineStr の `<rPh>` の `<t>`。`<rPh>` を見たら作る
  mut phonetic : StringBuilder?
  /// `<f>` があれば、その属性と中身
  mut formula : RawFormula?
  /// `<c>` の中で開いている要素の局所名（`v`、`f`、`is`、`r`、`t`、`rPh` …）
  path : Array[BytesView]
}

///|
/// `<f>` の `t`。
priv enum FormulaType {
  Normal
  Shared
  ArrayFormula
  DataTable
}

///|
/// 読んでいる `<f>`。
priv struct RawFormula {
  kind : FormulaType
  si : Int32?
  ref_ : String?
  text : StringBuilder
}

///|
/// シートの部品を読む。sheetData は引き出し型で読み、ほかの子（cols、mergeCells など）は木にして読む。
/// 10MB ほどのシートで、セルごとに木を作らないため。
fn[P : PartSource] read_sheet(
  archive : P,
  part : String,
  sheet : @core.Sheet,
  strings : SharedStrings,
  date_system : @core.DateSystem,
  dynamic_cm : Array[Int32],
  value_errors : Map[Int32, @core.ErrorValue],
  layout? : SheetSource,
  table_ids? : Array[String],
) -> SharedFormulas raise XlsxError {
  // 開くときは部品を展開しながら塊ごとに読む。保存（layout を渡す）は、書き戻しが元の部品の文字を切り出すので
  // 丸ごと展開し、写さずに読む（位置は BOM を外した l.src と同じに数える）。
  // WHY 丸ごとのときに streaming の読み手へ feed しない: feed は塊を写すので、9.6MB の部品が 2 つ並び、
  // 保存の footprint の山が約 9MB 高かった（2026-12-06、open-bench の save の段）
  let (r, chunks) = match layout {
    Some(l) => {
      guard part_bytes(archive, part) is Some(bytes) else {
        raise fail(part, "part not found")
      }
      let (bom, body) = @xml.strip_bom(bytes)
      l.set_src(bom, body)
      (@xml.Reader(body), None)
    }
    None =>
      match archive.chunks(part) {
        Some(c) => (@xml.Reader::streaming(), Some(c))
        None => raise fail(part, "part not found")
      }
  }
  let mut first_chunk = true
  let shared : SharedFormulas = { groups: {}, members: {}, }
  let mut row = -1
  let mut col = -1
  // 今の行の、書式だけのセルの書き手
  let mut writer = sheet.row_writer(-1)
  let mut cell : CellState? = None
  // sheetData の外の子を木にするときの始まり
  let mut subtree_start = -1
  while true {
    let step = r.step() catch { e => raise fail(part, "\{e}") }
    let ev = match step {
      Ev(ev) => ev
      End => break
      NeedMore => {
        guard chunks is Some(chunks) else {
          abort("a reader over the whole part does not need more")
        }
        let (chunk, last) = (chunks.next)()
        let chunk = if first_chunk { @xml.strip_bom(chunk).1 } else { chunk }
        first_chunk = false
        r.feed(chunk, last~)
        continue
      }
    }
    let depth = r.depth()
    if subtree_start >= 0 {
      if ev is EndTag(_) && depth == 1 {
        apply_subtree(
          part,
          sheet,
          r.view(subtree_start, r.event_end()),
          table_ids?,
        )
        subtree_start = -1
        r.keep(None)
      }
      continue
    }
    match ev {
      // 根の worksheet
      StartTag(tag) if parent_depth(tag, depth) == 0 =>
        if layout is Some(l) {
          let local_part = tag_local(tag.name)
          l.prefix = @xml.utf8_string(
            tag.name[0:tag.name.length() - local_part.length()],
          )
        }
      // worksheet の直下の子。流して読む道はタグの名前をバイト列で持ち、ここで見るのは sheetData と dimension の
      // 2 つだけなので、WorksheetChild::parse に渡す文字列に直さずにバイト列のまま比べる
      StartTag(tag) if parent_depth(tag, depth) == 1 =>
        if tag_local(tag.name) == b"sheetData" {
          if layout is Some(l) {
            l.data = Some({
              start: r.event_start(),
              tag_end: r.event_end(),
              close: None,
              end: r.event_end(),
            })
          }
        } else if tag.self_closing {
          if layout is Some(l) && tag_local(tag.name) == b"dimension" {
            l.dimension = Some({
              start: r.event_start(),
              tag_end: r.event_end(),
              close: None,
              end: r.event_end(),
            })
          }
          apply_subtree(
            part,
            sheet,
            r.view(r.event_start(), r.event_end()),
            table_ids?,
          )
        } else {
          // 終わりで木にして読むので、塊を受け取っても頭から残す
          subtree_start = r.event_start()
          r.keep(Some(subtree_start))
        }
      StartTag(tag) => {
        let name = tag_local(tag.name)
        match cell {
          Some(c) => if !tag.self_closing { c.path.push(name) }
          None =>
            if name == b"row" {
              row = match attr_view(tag, b"r") {
                Some(v) => attr_index(part, v) - 1
                None => row + 1
              }
              col = -1
              read_row_info(part, sheet, tag, row)
              writer = sheet.row_writer(row)
              if layout is Some(l) {
                l.rows.push({
                  row,
                  from: row,
                  span: {
                    start: r.event_start(),
                    tag_end: r.event_end(),
                    close: None,
                    end: r.event_end(),
                  },
                })
              }
            } else if name == b"c" {
              // セルの数だけ通るので、属性は 1 回の走査で拾う
              let mut r_attr = None
              let mut s_attr = None
              let mut t_attr = None
              let mut cm_attr = None
              let mut vm_attr = None
              let attrs = tag.cursor()
              while attrs.advance() {
                if attrs.name_is(b"r") {
                  r_attr = Some(unescaped(attrs.raw()))
                } else if attrs.name_is(b"s") {
                  s_attr = Some(unescaped(attrs.raw()))
                } else if attrs.name_is(b"t") {
                  t_attr = Some(@xml.attr_value(attrs.raw()))
                } else if attrs.name_is(b"cm") {
                  cm_attr = Some(unescaped(attrs.raw()))
                } else if attrs.name_is(b"vm") {
                  vm_attr = Some(unescaped(attrs.raw()))
                }
              }
              let at = cell_ref_of(part, r_attr, row, col)
              col = at.col
              let style = match s_attr {
                Some(v) => attr_index(part, v)
                None => 0
              }
              // 型の無い空要素は値も式も無いセル（finish_cell で Empty になる）。実際のブックではセルの 98% がこれなので、
              // CellState と StringBuilder を作らずに置く
              if tag.self_closing && t_attr is None {
                model(
                  part,
                  if at.row == row {
                    writer.set_blank(at.col, style)
                  } else {
                    sheet.set(at, sheet.blank(style))
                  },
                )
                continue
              }
              let c : CellState = {
                at,
                style,
                kind: t_attr.unwrap_or("n"),
                dynamic: match cm_attr {
                  Some(v) => dynamic_cm.contains(attr_index(part, v))
                  None => false
                },
                rich_error: vm_attr.bind(v => {
                  value_errors.get(attr_index(part, v))
                }),
                value: StringBuilder(),
                phonetic: None,
                formula: None,
                path: [],
              }
              if tag.self_closing {
                finish_cell(part, sheet, c, strings, shared, date_system)
              } else {
                cell = Some(c)
              }
            }
        }
        if cell is Some(c) && name == b"f" {
          c.formula = Some({
            kind: match raw_attr(tag, b"t") {
              None | Some("normal") => Normal
              Some("shared") => Shared
              Some("array") => ArrayFormula
              Some("dataTable") => DataTable
              Some(other) =>
                raise fail(
                  part,
                  "unknown formula type t=\"\{other}\" at \{c.at.to_a1()}",
                )
            },
            si: match raw_attr(tag, b"si") {
              Some(v) => Some(parse_index(part, v))
              None => None
            },
            ref_: raw_attr(tag, b"ref"),
            text: StringBuilder(),
          })
        }
      }
      EndTag(name~, ..) =>
        match cell {
          Some(c) =>
            if tag_local(name) == b"c" && c.path.is_empty() {
              finish_cell(part, sheet, c, strings, shared, date_system)
              cell = None
            } else {
              c.path.pop() |> ignore
            }
          None =>
            if layout is Some(l) {
              match tag_local(name) {
                b"row" => close_span(l.rows.last().map(x => x.span), r)
                b"sheetData" => close_span(l.data, r)
                _ => ()
              }
            }
        }
      Text(raw) | CData(raw) =>
        if cell is Some(c) {
          let text = match ev {
            Text(_) => @xml.unescape_utf8(raw)
            _ => @xml.utf8_string(raw)
          }
          // inlineStr の規則（r/t をつなぎ、rPh は読みに分ける）は shared_strings.mbt の rich_text と phonetic_text と同じ。
          // セルごとに木を作らないよう、ここは引き出し型で同じ規則を書く。
          match c.path {
            [b"v"] => c.value.write_string(text)
            [b"f"] => if c.formula is Some(f) { f.text.write_string(text) }
            [b"is", b"t"] | [b"is", b"r", b"t"] => c.value.write_string(text)
            [b"is", b"rPh", b"t"] =>
              match c.phonetic {
                Some(b) => b.write_string(text)
                None => c.phonetic = Some(StringBuilder()..write_string(text))
              }
            _ => ()
          }
        }
      _ => ()
    }
  }
  expand_shared(part, sheet, shared)
  read_cell_notes(archive, part, sheet)
  sheet.shrink_to_fit()
  shared
}

///|
/// 共有の式の、基準でないセルの式を、基準の式をずらして入れる。基準は子より後に書かれていてもよい。
/// ずらせない式（src/formula が読めない式）のセルは式を None のまま残す。
/// そのセルは Book::shared_formula で組を引けるので、式が無いセルとは区別できる。
/// 基準の無い組の子は、式を作れず区別もできないので断る。
fn expand_shared(
  part : String,
  sheet : @core.Sheet,
  shared : SharedFormulas,
) -> Unit raise XlsxError {
  // 組の式は組ごとに 1 度だけ読む（子のセルの数だけ読み直さない）。読めない式は None
  let parsed : Map[Int32, @formula.Expr?] = Map([])
  for at, si in shared.members {
    guard shared.groups.get(si) is Some(g) else {
      raise fail(part, "shared formula si=\{si} at \{at.to_a1()} has no anchor")
    }
    guard g.anchor != at else { continue }
    guard sheet.get(at) is Some(cell) && cell.formula is None else { continue }
    let expr = match parsed.get(si) {
      Some(e) => e
      None => {
        let e = Some(@formula.parse(g.formula)) catch { _ => None }
        parsed[si] = e
        e
      }
    }
    // @formula.shift_formula と同じ（読み、ずらし、綴りに戻す）
    guard expr is Some(e) else { continue }
    let formula = e
      .shift(at.row - g.anchor.row, at.col - g.anchor.col)
      .to_formula()
    sheet.set(at, cell.with_formula(Some(@core.Formula::normal(formula))))
    |> ignore
  }
}

///|
/// 開始タグを返した直後の depth から、その要素の親の深さを出す。空要素は depth を増やさない。
fn parent_depth(tag : @xml.RawTag, depth : Int32) -> Int32 {
  if tag.self_closing {
    depth
  } else {
    depth - 1
  }
}

///|
/// `<c>` の番地。r が無ければ、同じ行の直前のセルの次の列（prev_col は行の始めで -1）。
/// 読むとき（read_sheet）と書き戻すとき（SheetSource::row_cells）で同じ数え方にするため、ここだけで決める。
fn cell_ref(
  part : String,
  tag : @xml.RawTag,
  row : Int32,
  prev_col : Int32,
) -> @core.CellRef raise XlsxError {
  cell_ref_of(part, attr_view(tag, b"r"), row, prev_col)
}

///|
/// cell_ref の、r 属性の値（attr_view で切り出したもの）を受け取る形。
fn cell_ref_of(
  part : String,
  r : BytesView?,
  row : Int32,
  prev_col : Int32,
) -> @core.CellRef raise XlsxError {
  match r {
    Some(v) =>
      match @core.CellRef::parse_ascii(v) {
        Some(a) => a
        None => raise fail(part, "bad cell reference \{@xml.utf8_string(v)}")
      }
    None => { row, col: prev_col + 1, }
  }
}

///|
/// 属性の値を、逃がし（`&amp;` など）が無ければ書かれたまま切り出す。セルの数だけ呼ぶ r と s に使い、文字列を作らない。
fn attr_view(tag : @xml.RawTag, name : BytesView) -> BytesView? {
  tag.attr(name).map(unescaped)
}

///|
/// 属性の書かれたままの値を、逃がしが無ければそのまま、あれば戻した値のバイト列にする。
fn unescaped(raw : BytesView) -> BytesView {
  for i in 0..<raw.length() {
    if raw.unsafe_get(i) == b'&' {
      return @utf8.encode(@xml.attr_value(raw))
    }
  }
  raw
}

///|
/// attr_view で切り出した属性の値を、整数として読む。0 から 9 だけの値は文字列を作らずに読み、
/// ほかの形（符号、空白など）は parse_index と同じ規則で読む。
fn attr_index(part : String, v : BytesView) -> Int32 raise XlsxError {
  let n = v.length()
  if n > 0 && n <= 9 {
    let mut x = 0
    for i in 0..<n {
      let d = v.unsafe_get(i).to_int() - '0'
      guard d >= 0 && d <= 9 else {
        return parse_index(part, @xml.utf8_string(v))
      }
      x = x * 10 + d
    }
    return x
  }
  parse_index(part, @xml.utf8_string(v))
}

///|
fn raw_attr(tag : @xml.RawTag, name : BytesView) -> String? {
  tag.attr(name).map(@xml.attr_value)
}

///|
/// 前後の空白は除く。XSD の数の型は whiteSpace が collapse で、Excel Online は共有文字列の番号を `<v>2 </v>` と書く。
fn parse_index(part : String, s : StringView) -> Int32 raise XlsxError {
  @string.parse_int(s.trim(chars=" \t\r\n")) catch {
    _ => raise fail(part, "\"\{s}\" is not an integer")
  }
}

///|
fn read_row_info(
  part : String,
  sheet : @core.Sheet,
  tag : @xml.RawTag,
  row : Int32,
) -> Unit raise XlsxError {
  let flag = (name : BytesView) => {
    match raw_attr(tag, name) {
      Some(v) => parse_bool(part, v)
      None => false
    }
  }
  // customHeight の無い ht は、Excel が中身に合わせて書いた高さ
  let height : @core.RowHeight? = match raw_attr(tag, b"ht") {
    Some(v) if flag(b"customHeight") => Some(Custom(parse_number(part, v)))
    Some(v) => Some(Fitted(parse_number(part, v)))
    None => None
  }
  let hidden = flag(b"hidden")
  let style = if flag(b"customFormat") {
    match raw_attr(tag, b"s") {
      Some(v) => Some(parse_index(part, v))
      None => None
    }
  } else {
    None
  }
  let outline_level = match raw_attr(tag, b"outlineLevel") {
    Some(v) => parse_index(part, v)
    None => 0
  }
  let collapsed = flag(b"collapsed")
  if height is Some(_) ||
    hidden ||
    style is Some(_) ||
    outline_level > 0 ||
    collapsed {
    model(
      part,
      sheet.set_row_info(
        row,
        Some({ height, hidden, style, outline_level, collapsed, }),
      ),
    )
  }
}

///|
fn[T] model(
  part : String,
  r : Result[T, @core.ModelError],
) -> T raise XlsxError {
  let e = match r {
    Ok(v) => return v
    Err(e) => e
  }
  let message = match e {
    OutOfBounds(what) => "out of bounds: \{what}"
    OverlappingMerge(a, b) => "merge \{a.to_a1()} overlaps \{b.to_a1()}"
    OverlappingColumns(min, max) =>
      "col \{min + 1}..\{max + 1} overlaps another col"
    InvalidSheetName(n) => "invalid sheet name \{n}"
    DuplicateSheetName(n) => "duplicate sheet name \{n}"
    DuplicateDefinedName(n) => "duplicate defined name \{n}"
    EmptyRanges => "empty ranges"
    NoSheet(n) => "no sheet \{n}"
    SplitsArray(at, r) =>
      "the edit splits the array formula at \{at} (\{r.to_a1()})"
    SplitsMerge(sheet, r) =>
      "the edit splits the merge \{r.to_a1()} on \{sheet}"
    SplitsSpill(at, r) =>
      "the edit splits the spilled range of \{at} (\{r.to_a1()})"
    SplitsFilter(sheet, r) =>
      "the edit splits the auto filter \{r.to_a1()} on \{sheet}"
    UnreadableFormula(at, f) => "cannot read the formula at \{at}: \{f}"
    LastVisibleSheet(n) => "deleting \{n} leaves no visible sheet"
    OverlappingValidation(a, b) =>
      "data validation \{a.to_a1()} overlaps \{b.to_a1()}"
    NoRule(r) => "no rule \{r}"
    InvalidTable(name, why) => "the table \{name} is refused: \{why}"
  }
  raise fail(part, message)
}

///|
fn finish_cell(
  part : String,
  sheet : @core.Sheet,
  c : CellState,
  strings : SharedStrings,
  shared : SharedFormulas,
  date_system : @core.DateSystem,
) -> Unit raise XlsxError {
  let v = c.value.to_string()
  guard c.kind is ("n" | "s" | "b" | "e" | "str" | "inlineStr" | "d") else {
    raise fail(part, "unknown cell type t=\"\{c.kind}\" at \{c.at.to_a1()}")
  }
  let value : @core.Value = match c.kind {
    _ if v.is_empty() && c.kind != "inlineStr" && c.kind != "str" => Empty
    "n" => Number(parse_number(part, v))
    "s" => {
      let i = parse_index(part, v)
      guard i >= 0 && i < strings.texts.length() else {
        raise fail(part, "shared string \{i} at \{c.at.to_a1()} does not exist")
      }
      Text(strings.texts[i])
    }
    "b" => Bool(parse_bool(part, v))
    "e" =>
      match (@core.ErrorValue::from_excel(v), c.rich_error) {
        // Excel は <v> に書けないエラーを #VALUE! にし、本当の種類をリッチな値に持つ
        (Some(Value), Some(e)) => Error(e)
        (Some(e), _) => Error(e)
        (None, _) =>
          raise fail(part, "unknown error value \{v} at \{c.at.to_a1()}")
      }
    "str" | "inlineStr" => Text(decode_xstring(v))
    "d" =>
      // シリアル値はブックの基準で持つ。1904 年基準なら 1462 日を引く
      Number(
        iso_to_serial(part, v) -
        (if date_system is Date1904 { 1462.0 } else { 0.0 }),
      )
    other =>
      raise fail(part, "unknown cell type t=\"\{other}\" at \{c.at.to_a1()}")
  }
  let formula : @core.Formula? = match c.formula {
    None => None
    // 表の計算（What-If 分析のデータテーブル）の値は Excel が置く結果で、式は TABLE() を表す。
    // core の式の文法に無いので式として持たず、値だけのセルにする
    Some({ kind: DataTable, .. }) => None
    Some({ kind: Normal | ArrayFormula, text, .. }) if text.is_empty() => None
    Some({ kind: Shared, si, ref_, text, }) => {
      let text = text.to_string()
      guard si is Some(si) else {
        raise fail(part, "shared formula without si at \{c.at.to_a1()}")
      }
      shared.members.set(c.at, si)
      if text.is_empty() {
        None
      } else {
        let range = match ref_ {
          Some(r) => @core.Range::parse(r)
          None => None
        }
        shared.groups.set(si, { si, anchor: c.at, range, formula: text, })
        Some(@core.Formula::normal(text))
      }
    }
    // 配列数式は範囲の左上のセルが式を持つ。ref が無ければそのセルだけの範囲
    Some({ kind: ArrayFormula, ref_, text, .. }) => {
      let range = match ref_ {
        Some(r) =>
          match @core.Range::parse(r) {
            Some(range) => range
            None => raise fail(part, "bad array formula ref \{r}")
          }
        None => { start: c.at, end: c.at, }
      }
      let kind : @core.FormulaKind = if c.dynamic {
        Spill(range)
      } else {
        Array(range)
      }
      Some({ text: text.to_string(), kind, })
    }
    Some({ kind: Normal, text, .. }) =>
      Some(@core.Formula::normal(text.to_string()))
  }
  let cell : @core.Cell = match (value, formula) {
    (Empty, None) => sheet.blank(c.style)
    _ => {
      // 読みは、式の無い文字のセルだけが持つ（式の結果の文字に <rPh> は無い）
      let phonetic = match (value, formula, c.kind) {
        (Text(_), None, "s") => strings.phonetics[parse_index(part, v)]
        (Text(_), None, "inlineStr") =>
          c.phonetic.map(b => decode_xstring(b.to_string()))
        _ => None
      }
      @core.Cell::new(value, formula?, style=c.style, phonetic?)
    }
  }
  model(part, sheet.set(c.at, cell))
}

///|
/// `t="d"` の ISO 8601 の日付（`2027-02-22` か `2027-02-22T09:30:00`）を、1900 年基準のシリアル値にする。
/// 範囲の外の日付と、時刻の範囲の外（25 時など）は断る。
fn iso_to_serial(part : String, s : String) -> Double raise XlsxError {
  let bad = fail(part, "bad ISO date \{s}")
  let (date, time) = match s.split_once("T") {
    Some((d, t)) => (d, t)
    None => (s[:], ""[:])
  }
  let ds = date.split("-").to_array()
  guard ds.length() == 3 else { raise bad }
  let y = @string.parse_int(ds[0]) catch { _ => raise bad }
  let m = @string.parse_int(ds[1]) catch { _ => raise bad }
  let d = @string.parse_int(ds[2]) catch { _ => raise bad }
  guard m >= 1 &&
    m <= 12 &&
    d >= 1 &&
    d <= @core.days_in_month(y, m) &&
    @core.date_to_serial(y, m, d) is Some(serial) else {
    raise bad
  }
  if time.is_empty() {
    return serial.to_double()
  }
  let ts = time.split(":").to_array()
  guard ts.length() >= 2 else { raise bad }
  let h = @string.parse_int(ts[0]) catch { _ => raise bad }
  let mi = @string.parse_int(ts[1]) catch { _ => raise bad }
  let sec = if ts.length() >= 3 {
    @string.parse_double(ts[2].trim_end(chars="Z")) catch {
      _ => raise bad
    }
  } else {
    0.0
  }
  guard h >= 0 && h < 24 && mi >= 0 && mi < 60 && sec >= 0.0 && sec < 60.0 else {
    raise bad
  }
  serial.to_double() + @core.time_to_fraction(h, mi, sec)
}

///|
/// worksheet の直下の、sheetData でない子を読む。bytes がその要素の書かれたままの形。
/// table_ids を渡すと、tableParts の関係の id を足す（表の部品はシートの関係の先にあり、ここでは読めない）。
fn apply_subtree(
  part : String,
  sheet : @core.Sheet,
  bytes : BytesView,
  table_ids? : Array[String],
) -> Unit raise XlsxError {
  let e = (@xml.parse_bytes(bytes) catch { err => raise fail(part, "\{err}") }).root()
  match WorksheetChild::parse(local_name(e.name)) {
    Some(SheetFormatPr) => {
      if attr_double(part, e, "defaultRowHeight") is Some(h) {
        sheet.set_default_row_height(h)
      }
      sheet.set_default_col_width(attr_double(part, e, "defaultColWidth"))
    }
    Some(SheetViews) =>
      if child(e, "sheetView").bind(v => child(v, "pane")) is Some(pane) &&
        pane.attr("state") is Some("frozen" | "frozenSplit") {
        let rows = attr_double(part, pane, "ySplit").unwrap_or(0.0).to_int()
        let cols = attr_double(part, pane, "xSplit").unwrap_or(0.0).to_int()
        model(part, sheet.set_freeze(Some({ rows, cols, })))
      }
    Some(Cols) =>
      for c in children(e, "col") {
        model(part, sheet.add_columns(read_col(part, c)))
      }
    Some(MergeCells) =>
      for m in children(e, "mergeCell") {
        model(part, sheet.add_merge(range_attr(part, m, "ref")))
      }
    Some(AutoFilter) =>
      model(
        part,
        sheet.set_auto_filter(
          Some({
            range: range_attr(part, e, "ref"),
            columns: filter_columns(part, e),
          }),
        ),
      )
    Some(ConditionalFormatting) =>
      model(
        part,
        sheet.add_conditional_format({
          ranges: sqref(part, e),
          rules: {
            let rules = []
            for r in children(e, "cfRule") {
              rules.push(cf_rule(part, r))
            }
            rules
          },
        }),
      )
    Some(DataValidations) =>
      for dv in children(e, "dataValidation") {
        model(part, sheet.add_validation(validation(part, dv)))
      }
    Some(TableParts) =>
      if table_ids is Some(ids) {
        for t in children(e, "tablePart") {
          let attrs : Map[String, String] = Map([])
          for a in t.attrs {
            attrs[a.name] = a.value()
          }
          if rel_id(attrs) is Some(id) {
            ids.push(id)
          }
        }
      }
    _ => ()
  }
}

///|
fn range_attr(
  part : String,
  e : @xml.Element,
  name : StringView,
) -> @core.Range raise XlsxError {
  guard e.attr(name) is Some(s) else {
    raise fail(part, "<\{e.name}> without \{name}")
  }
  match @core.Range::parse(s) {
    Some(r) => r
    None => raise fail(part, "bad range \{s} in <\{e.name}>")
  }
}

///|
/// 空白で区切った範囲の並び。
fn sqref(part : String, e : @xml.Element) -> Array[@core.Range] raise XlsxError {
  guard e.attr("sqref") is Some(s) else {
    raise fail(part, "<\{e.name}> without sqref")
  }
  let out = []
  for piece in s.split(" ") {
    if piece.is_empty() {
      continue
    }
    match @core.Range::parse(piece) {
      Some(r) => out.push(r)
      None => raise fail(part, "bad range \{piece} in sqref")
    }
  }
  guard out.length() > 0 else { raise fail(part, "empty sqref") }
  out
}

///|
fn formulas(e : @xml.Element, name : StringView) -> Array[String] {
  children(e, name).map(f => f.text()).to_array()
}

///|
fn comparison(
  part : String,
  operator : String,
  f1 : String?,
  f2 : String?,
) -> @core.Comparison raise XlsxError {
  guard f1 is Some(a) else {
    raise fail(part, "operator \{operator} without a formula")
  }
  let fs = match (operator, f2) {
    ("between" | "notBetween", Some(b)) => [a, b]
    ("between" | "notBetween", None) =>
      raise fail(part, "operator \{operator} needs two formulas")
    _ => [a]
  }
  guard @core.Comparison::of_operator(operator, fs) is Some(c) else {
    raise fail(part, "unknown operator \{operator}")
  }
  c
}

///|
fn cf_rule(part : String, r : @xml.Element) -> @core.CfRule raise XlsxError {
  let fs = formulas(r, "formula")
  let kind : @core.CfKind = match r.attr("type").unwrap_or("") {
    "expression" => {
      guard fs.get(0) is Some(f) else {
        raise fail(part, "expression rule without a formula")
      }
      Expression(f)
    }
    "cellIs" =>
      CellIs(
        comparison(
          part,
          // cfRule の operator には既定値が無い（入力規則と違う）
          match r.attr("operator") {
            Some(op) => op
            None => raise fail(part, "cellIs rule without an operator")
          },
          fs.get(0),
          fs.get(1),
        ),
      )
    "duplicateValues" => DuplicateValues
    "uniqueValues" => UniqueValues
    // Excel は、これらの種類に同じ意味の式（notContainsBlanks なら LEN(TRIM(A1))>0）を
    // <formula> に書くので、式の規則として評価する。式の無いものは解釈しない種類として残す。
    "containsBlanks"
    | "notContainsBlanks"
    | "containsText"
    | "notContainsText"
    | "beginsWith"
    | "endsWith"
    | "containsErrors"
    | "notContainsErrors"
    | "timePeriod" as other =>
      match fs.get(0) {
        Some(f) => Expression(f)
        None => Unsupported(other)
      }
    other => Unsupported(other)
  }
  {
    kind,
    priority: match attr_int(part, r, "priority") {
      Some(p) => p
      None => raise fail(part, "cfRule without a priority")
    },
    stop_if_true: attr_bool(part, r, "stopIfTrue", false),
    dxf: attr_int(part, r, "dxfId"),
  }
}

///|
fn validation(
  part : String,
  dv : @xml.Element,
) -> @core.DataValidation raise XlsxError {
  let f1 = formulas(dv, "formula1").get(0)
  let f2 = formulas(dv, "formula2").get(0)
  let op = dv.attr("operator").unwrap_or("between")
  let need = () => {
    match f1 {
      Some(f) => f
      None => raise fail(part, "dataValidation without formula1")
    }
  }
  let kind : @core.ValidationKind = match dv.attr("type").unwrap_or("none") {
    "none" => AnyValue
    "list" => List(need())
    "custom" => Custom(need())
    "whole" => Whole(comparison(part, op, f1, f2))
    "decimal" => Decimal(comparison(part, op, f1, f2))
    "date" => Date(comparison(part, op, f1, f2))
    "time" => Time(comparison(part, op, f1, f2))
    "textLength" => TextLength(comparison(part, op, f1, f2))
    other => raise fail(part, "unknown dataValidation type \{other}")
  }
  fn message(
    title : StringView,
    text : StringView,
  ) -> @core.ValidationMessage? {
    match (dv.attr(title), dv.attr(text)) {
      (None, None) => None
      (t, x) => Some({ title: t.unwrap_or(""), text: x.unwrap_or(""), })
    }
  }

  {
    ranges: sqref(part, dv),
    kind,
    allow_blank: attr_bool(part, dv, "allowBlank", false),
    // showDropDown="1" は「ドロップダウンを出さない」の意味
    show_dropdown: !attr_bool(part, dv, "showDropDown", false),
    error_style: match dv.attr("errorStyle").unwrap_or("stop") {
      "warning" => Warning
      "information" => Information
      "stop" => Stop
      other => raise fail(part, "unknown errorStyle \{other}")
    },
    show_prompt: attr_bool(part, dv, "showInputMessage", false),
    show_error: attr_bool(part, dv, "showErrorMessage", false),
    prompt: message("promptTitle", "prompt"),
    error: message("errorTitle", "error"),
  }
}

///|
/// `<col>` を列の情報にする。保存で `<cols>` を書き直すときも、元の `<col>` をこれで読んで比べる。
fn read_col(
  part : String,
  c : @xml.Element,
) -> @core.ColumnInfo raise XlsxError {
  guard attr_int(part, c, "min") is Some(min) &&
    attr_int(part, c, "max") is Some(max) else {
    raise fail(part, "col without min or max")
  }
  {
    min: min - 1,
    max: max - 1,
    width: attr_double(part, c, "width"),
    hidden: attr_bool(part, c, "hidden", false),
    style: attr_int(part, c, "style"),
    outline_level: attr_int(part, c, "outlineLevel").unwrap_or(0),
    collapsed: attr_bool(part, c, "collapsed", false),
  }
}
