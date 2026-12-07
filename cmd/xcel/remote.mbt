///|
/// 動いている xcel-serve を通すコマンド（set、format、row-height、col-width、hide-rows、show-rows、hide-cols、show-cols、filter、merge、unmerge、set-validation、
/// delete-validation、set-cf、delete-cf、add-sheet、rename-sheet、delete-sheet、insert-rows、delete-rows、insert-cols、delete-cols、insert-cells、delete-cells、move、sort、changes、save、comments、reply、resolve）。
/// 書き込みはサーバーの 1 点を通すので、CLI はファイルを直に書かない。サーバーが無ければ断る。
priv enum RemoteOp {
  /// 書く先と、打ったままの文字。ブックの日付の基準が分かってから @view.parse_input で読む
  Set(sheet~ : String?, target~ : SetTarget)
  /// 行か列の挿入と削除。送る先の口は @view.line_edit_path が編集から決める
  Lines(sheet~ : String?, edit~ : @core.LineEdit)
  /// セルの挿入か削除。shift が down か right なら挿入（@view.CellsBody）
  Cells(sheet~ : String?, range~ : @core.Range, shift~ : @core.CellShift)
  /// 行の高さか列の幅。size が None なら既定に戻す
  Size(
    sheet~ : String?,
    axis~ : @core.Axis,
    at~ : Int32,
    count~ : Int32,
    size~ : Double?,
  )
  /// 行か列を隠すか見せる
  Hidden(
    sheet~ : String?,
    axis~ : @core.Axis,
    at~ : Int32,
    count~ : Int32,
    hidden~ : Bool,
  )
  /// オートフィルターを置くか外す（filter が None）
  Filter(sheet~ : String?, filter~ : @core.AutoFilter?)
  /// シートの足し、名前の変更、削除。本文はそのまま送る
  Sheet(op~ : @view.SheetOp, body~ : @view.SheetBody)
  /// 結合か解除
  Merge(sheet~ : String?, op~ : @view.MergeOp, range~ : @core.Range)
  /// 入力規則か条件付き書式の規則を足す、置き換える、消す
  Rule(sheet~ : String?, op~ : @view.RuleOp, action~ : @view.RuleAction)
  /// 範囲を動かす（切り取りと貼り付け）。to_sheet が None なら sheet と同じシート
  Move(
    sheet~ : String?,
    from~ : @core.Range,
    to_sheet~ : String?,
    to~ : @core.CellRef,
  )
  /// 範囲の行を鍵で並べ替える
  Sort(
    sheet~ : String?,
    range~ : @core.Range,
    keys~ : Array[@core.SortKey],
    header~ : Bool,
    case_sensitive~ : Bool,
  )
  /// 範囲の書式を変える
  Format(
    sheet~ : String?,
    range~ : @core.Range,
    patch~ : @core.FormatPatch,
    border~ : @core.RangeBorder?,
  )
  Changes(clear~ : Bool)
  Save
  Comments
  /// changed は Claude が返事の前に変えた範囲（`D6:D8` か `シート!D6:D8`）。読むのはサーバー
  Reply(id~ : String, text~ : String, changed~ : Array[String])
  Resolve(id~ : String, reopen~ : Bool)
}

///|
/// set の書く先と打った文字（input）。番地と打った文字の並び（1 回の POST /api/set で書き、版は 1 つ上がる）か、
/// キーの欄の値と欄の見出し（サーバーが書くときに番地に直す）。
priv enum SetTarget {
  Cells(Array[(@core.CellRef, String)])
  Key(
    key~ : String,
    value~ : String,
    column~ : String,
    header~ : @view.HeaderRows?,
    input~ : String,
  )
}

///|
/// xcel set --cells で 1 回に書けるセルの数。
const SET_CELLS_MAX : Int32 = 65536

///|
/// --cells の JSON（`{"A1": "=B1", "B2": "'12"}`。値は 1 セルの set に打つのと同じ文字）を、番地と文字の並びにする。
/// 並びは行、列の順。
fn parse_set_cells(
  text : String,
) -> Array[(@core.CellRef, String)] raise UsageError {
  let j = @json.parse(text) catch {
    _ => raise UsageError("--cells が JSON でない: " + text)
  }
  guard j is Object(o) else {
    raise UsageError(
      "--cells は番地と打つ文字のオブジェクトで書く（{\"A1\": \"=B1\", \"B2\": \"12\"}）",
    )
  }
  guard !o.is_empty() else { raise UsageError("--cells が空") }
  guard o.length() <= SET_CELLS_MAX else {
    raise UsageError(
      "--cells は 1 回に \{SET_CELLS_MAX} セルまで（\{o.length()} セル）。分けて書く",
    )
  }
  let out = []
  let seen : Map[@core.CellRef, String] = Map([])
  for a1, v in o {
    // 番地は Excel と同じく小文字でも受ける
    guard @core.CellRef::parse(a1.to_upper()) is Some(at) else {
      raise UsageError("--cells: not a cell address: " + a1)
    }
    // a1 と A1 のように、同じセルを 2 回書く指定は、どちらを書くかが決まらないので断る
    if seen.get(at) is Some(first) {
      raise UsageError("--cells: \{first} と \{a1} は同じセル")
    }
    seen[at] = a1
    guard v is String(input) else {
      raise UsageError(
        "--cells: \{a1} の値は文字で書く（数も \"12\"、式は \"=B1\"、消すのは \"\"）",
      )
    }
    out.push((at, input))
  }
  out.sort_by((a, b) => {
    let r = a.0.row.compare(b.0.row)
    if r != 0 {
      r
    } else {
      a.0.col.compare(b.0.col)
    }
  })
  out
}

///|
/// args が標準入力から --cells を読む set（`--cells -`）か。main は、そのときだけ標準入力を読んで parse_remote に渡す。
fn reads_stdin(args : Array[String]) -> Bool {
  guard args is ["set", .. rest] else { return false }
  for i, a in rest {
    if a == "--cells=-" || (a == "--cells" && rest.get(i + 1) == Some("-")) {
      return true
    }
  }
  false
}

///|
priv struct RemoteCommand {
  path : String
  op : RemoteOp
}

///|
/// args がサーバーを通すコマンドなら読む。ほかのコマンドなら None（parse_command に任せる）。
/// stdin は、`set --cells -` のときに main が読んだ標準入力（reads_stdin）。
fn parse_remote(
  args : Array[String],
  stdin? : String,
) -> RemoteCommand? raise UsageError {
  guard args is [name, .. rest] else { return None }
  let bad = () => UsageError(usage_of(name))
  match name {
    "set" => {
      let (pos, flags) = parse_flags(rest, [
        "sheet", "key", "column", "header-rows", "cells",
      ])
      let sheet = flags.get("sheet")
      if flags.get("cells") is Some(cells) {
        guard pos is [path] &&
          flags.get("key") is None &&
          flags.get("column") is None &&
          flags.get("header-rows") is None else {
          raise UsageError(
            "--cells は番地と値の引数、--key、--column、--header-rows と一緒に使えない。" +
            usage_of(name),
          )
        }
        let text = if cells == "-" {
          guard stdin is Some(t) else {
            raise UsageError("--cells - は標準入力の JSON を読む")
          }
          t
        } else {
          cells
        }
        return Some({
          path,
          op: Set(sheet~, target=Cells(parse_set_cells(text))),
        })
      }
      match (flags.get("key"), flags.get("column"), pos) {
        (Some(k), Some(column), [path, input]) => {
          guard k.split_once("=") is Some((key, value)) && key != "" else {
            raise UsageError("bad --key \{k}: 見出し=値")
          }
          let target = Key(
            key=key.to_owned(),
            value=value.to_owned(),
            column~,
            header=parse_header_rows(flags.get("header-rows")),
            input~,
          )
          Some({ path, op: Set(sheet~, target~), })
        }
        (None, None, [path, a1, input]) if flags.get("header-rows") is None => {
          // 番地は Excel と同じく小文字でも受ける
          guard @core.CellRef::parse(a1.to_upper()) is Some(at) else {
            raise UsageError("not a cell address: " + a1)
          }
          Some({ path, op: Set(sheet~, target=Cells([(at, input)])), })
        }
        _ => raise bad()
      }
    }
    "insert-rows" | "delete-rows" | "insert-cols" | "delete-cols" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      let (path, at, count) = match pos {
        [path, at] => (path, at, "1")
        [path, at, count] => (path, at, count)
        _ => raise bad()
      }
      let kind = if name.has_prefix("insert") { "insert" } else { "delete" }
      let (axis, at) : (@core.Axis, Int32) = if name.has_suffix("-rows") {
        (
          Rows,
          parse_row("row", at) catch {
            _ => raise UsageError("bad <行> \{at}: a row number from 1")
          },
        )
      } else {
        (
          Cols,
          parse_col(at) catch {
            _ => raise UsageError("bad <列> \{at}: column letters such as C")
          },
        )
      }
      let count = parse_count("count", count) catch {
        _ => raise UsageError("bad <数> \{count}: a number from 1")
      }
      let edit : @core.LineEdit = if kind == "insert" {
        Insert(axis~, at~, count~, across=Whole)
      } else {
        Delete(axis~, at~, count~, across=Whole)
      }
      Some({ path, op: Lines(sheet=flags.get("sheet"), edit~), })
    }
    "insert-cells" | "delete-cells" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "shift"])
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける（サーバーの parse_cells_body と同じ）
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      let insert = name == "insert-cells"
      guard flags.get("shift") is Some(s) else {
        raise UsageError(
          if insert {
            "--shift down か --shift right を付ける"
          } else {
            "--shift up か --shift left を付ける"
          },
        )
      }
      let shift = match @view.parse_shift(s, insert) {
        Ok(x) => x
        Err(m) => raise UsageError(m)
      }
      Some({ path, op: Cells(sheet=flags.get("sheet"), range~, shift~), })
    }
    "row-height" | "col-width" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, lines, size] else { raise bad() }
      let axis : @core.Axis = if name == "row-height" { Rows } else { Cols }
      let (first, last) = parse_line_range(axis, lines)
      let size = if size == "default" {
        None
      } else {
        // 10 進の数だけを受ける（1e3 や 0x10 は断る）。上限はサーバーが確かめる
        guard size != "" &&
          size.iter().all(c => (c >= '0' && c <= '9') || c == '.') else {
          raise UsageError("bad size \{size}: a number or default")
        }
        Some(@string.parse_double(size)) catch {
          _ => raise UsageError("bad size \{size}: a number or default")
        }
      }
      Some({
        path,
        op: Size(
          sheet=flags.get("sheet"),
          axis~,
          at=first,
          count=last - first + 1,
          size~,
        ),
      })
    }
    "hide-rows" | "show-rows" | "hide-cols" | "show-cols" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, lines] else { raise bad() }
      let (axis, hidden) : (@core.Axis, Bool) = match name {
        "hide-rows" => (Rows, true)
        "show-rows" => (Rows, false)
        "hide-cols" => (Cols, true)
        _ => (Cols, false)
      }
      let (first, last) = parse_line_range(axis, lines)
      Some({
        path,
        op: Hidden(
          sheet=flags.get("sheet"),
          axis~,
          at=first,
          count=last - first + 1,
          hidden~,
        ),
      })
    }
    "filter" => {
      let (pos, flags) = parse_flags(rest, ["sheet"], switches=["clear"])
      let filter = match (pos, flags.has("clear")) {
        ([_], true) => None
        ([_, text], false) => {
          let j = @json.parse(text) catch {
            _ => raise UsageError("フィルターが JSON でない: " + text)
          }
          guard !(j is Null) else {
            raise UsageError("外すときは --clear を使う")
          }
          // kept の列は元に戻すときだけ書けるので、CLI では受けない
          match @view.parse_filter(j, None, allow_kept=false) {
            Ok(f) => f
            Err(m) => raise UsageError(m)
          }
        }
        _ => raise bad()
      }
      Some({ path: pos[0], op: Filter(sheet=flags.get("sheet"), filter~), })
    }
    "add-sheet" => {
      guard rest is [path, sheet_name] else { raise bad() }
      Some({
        path,
        op: Sheet(op=AddSheet, body=Add(name=sheet_name, base=None)),
      })
    }
    "rename-sheet" => {
      guard rest is [path, sheet, sheet_name] else { raise bad() }
      Some({
        path,
        op: Sheet(
          op=RenameSheet,
          body=Rename(sheet~, name=sheet_name, base=None),
        ),
      })
    }
    "delete-sheet" => {
      guard rest is [path, sheet] else { raise bad() }
      Some({ path, op: Sheet(op=DeleteSheet, body=Delete(sheet~, base=None)), })
    }
    "move" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "to-sheet"])
      guard pos is [path, r, t] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(r.to_upper()) is Some(from) else {
        raise UsageError("not a range: " + r)
      }
      guard @core.CellRef::parse(t.to_upper()) is Some(to) else {
        raise UsageError("not a cell address: " + t)
      }
      Some({
        path,
        op: Move(
          sheet=flags.get("sheet"),
          from~,
          to_sheet=flags.get("to-sheet"),
          to~,
        ),
      })
    }
    "sort" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "key"], switches=[
        "header", "case-sensitive",
      ])
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      guard flags.get("key") is Some(text) else {
        raise UsageError("--key で並べる列を書く（B か B,C:desc）")
      }
      let keys = []
      for part in text.split(",") {
        let (col, descending) = match part.split_once(":") {
          None => (part, false)
          Some((c, "asc")) => (c, false)
          Some((c, "desc")) => (c, true)
          Some(_) =>
            raise UsageError("bad --key \{text}: 向きは :asc か :desc")
        }
        keys.push(@core.SortKey::{ col: parse_col(col), descending, })
      }
      Some({
        path,
        op: Sort(
          sheet=flags.get("sheet"),
          range~,
          keys~,
          header=flags.has("header"),
          case_sensitive=flags.has("case-sensitive"),
        ),
      })
    }
    "merge" | "unmerge" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      let op : @view.MergeOp = if name == "merge" { Merge } else { Unmerge }
      Some({ path, op: Merge(sheet=flags.get("sheet"), op~, range~), })
    }
    "set-validation" | "delete-validation" | "set-cf" | "delete-cf" => {
      let op : @view.RuleOp = if name.has_suffix("validation") {
        Validation
      } else {
        Cf
      }
      let key = @view.rule_key(op)
      let (pos, flags) = parse_flags(rest, ["sheet", key])
      let at = match flags.get(key) {
        Some(s) =>
          Some(
            match op {
              Validation => parse_index(key, s)
              Cf => parse_count(key, s)
            },
          )
        None => None
      }
      match (name.has_prefix("delete"), pos) {
        (true, [path]) => {
          guard at is Some(i) else {
            raise UsageError("--\{key} で消す規則を指す")
          }
          Some({
            path,
            op: Rule(sheet=flags.get("sheet"), op~, action=Delete(i)),
          })
        }
        (false, [path, text]) => {
          let rule = @json.parse(text) catch {
            _ => raise UsageError("規則が JSON でない: " + text)
          }
          guard rule is Object(_) else {
            raise UsageError("規則は JSON のオブジェクトで書く")
          }
          let action : @view.RuleAction = match at {
            Some(i) => Replace(i, rule)
            None => Add(rule)
          }
          Some({ path, op: Rule(sheet=flags.get("sheet"), op~, action~), })
        }
        _ => raise bad()
      }
    }
    "format" => {
      let (pos, flags) = parse_flags(
        rest,
        ["sheet", "num-fmt", "fill", "align", "border", "line"],
        switches=["bold", "no-bold", "wrap", "no-wrap"],
      )
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      let bold = match (flags.has("bold"), flags.has("no-bold")) {
        (true, true) =>
          raise UsageError("--bold と --no-bold は一緒に使えない")
        (true, false) => Some(true)
        (false, true) => Some(false)
        (false, false) => None
      }
      let wrap = match (flags.has("wrap"), flags.has("no-wrap")) {
        (true, true) =>
          raise UsageError("--wrap と --no-wrap は一緒に使えない")
        (true, false) => Some(true)
        (false, true) => Some(false)
        (false, false) => None
      }
      let fill = match flags.get("fill") {
        Some(f) =>
          match @view.parse_fill(f) {
            Some(x) => Some(x)
            None => raise UsageError("bad --fill \{f}: #RRGGBB or none")
          }
        None => None
      }
      let horizontal = match flags.get("align") {
        Some(a) =>
          match @view.parse_align(a) {
            Some(x) => Some(x)
            None =>
              raise UsageError(
                "bad --align \{a}: general, left, center or right",
              )
          }
        None => None
      }
      let patch : @core.FormatPatch = {
        // --num-fmt は書式の文字だけ（"0" は番号でなく、整数の書式の文字）
        num_fmt: flags.get("num-fmt").map(c => @core.NumFmtSpec::Code(c)),
        bold,
        fill,
        horizontal,
        wrap,
      }
      // 名前の検査と line だけの指定は、本文と同じ @view.parse_range_border で断る
      let border = match
        @view.parse_range_border(flags.get("border"), flags.get("line")) {
        Ok(b) => b
        Err(m) => raise UsageError(m)
      }
      guard border is Some(_) || patch != @core.FormatPatch::none() else {
        raise UsageError(
          "--num-fmt、--bold、--no-bold、--fill、--align、--wrap、--no-wrap、--border のどれかを渡す",
        )
      }
      Some({
        path,
        op: Format(sheet=flags.get("sheet"), range~, patch~, border~),
      })
    }
    "changes" => {
      let (pos, flags) = parse_flags(rest, [], switches=["clear"])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Changes(clear=flags.has("clear")), })
    }
    "save" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Save, })
    }
    "comments" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Some({ path, op: Comments, })
    }
    "reply" => {
      let (pos, flags) = parse_flags(rest, ["changed"])
      guard pos is [path, id, text] else { raise bad() }
      Some(reply_command(path, id, text, flags.get("changed")))
    }
    "resolve" => {
      let (pos, flags) = parse_flags(rest, [], switches=["reopen"])
      guard pos is [path, id] else { raise bad() }
      Some({ path, op: Resolve(id~, reopen=flags.has("reopen")), })
    }
    _ => None
  }
}

///|
/// `<行>[:<行>]`（1 から数える）か `<列>[:<列>]`（C や B:D）を、0 から数えた (最初, 最後) にする。
fn parse_line_range(
  axis : @core.Axis,
  lines : String,
) -> (Int32, Int32) raise UsageError {
  let one = (t : StringView) => {
    match axis {
      Rows =>
        parse_row("row", t) catch {
          _ => raise UsageError("bad <行> \{t}: a row number from 1")
        }
      Cols =>
        parse_col(t) catch {
          _ => raise UsageError("bad <列> \{t}: column letters such as C")
        }
    }
  }
  let (first, last) = match lines.split_once(":") {
    Some((a, b)) => (one(a), one(b))
    None => {
      let n = one(lines)
      (n, n)
    }
  }
  guard first <= last else {
    raise UsageError("bad range \{lines}: the first must not be after the last")
  }
  (first, last)
}

///|
/// コメントへの返事（CLI の xcel reply）。本文が空なら断る。changed は --changed の値（範囲をカンマで区切る）。
/// 範囲とシートを読むのはサーバー（cmd/xcel-serve の read_changed）で、ここでは区切るだけにする。
fn reply_command(
  path : String,
  id : String,
  text : String,
  changed : String?,
) -> RemoteCommand raise UsageError {
  guard text.trim() != "" else { raise UsageError("返事の本文が空") }
  let changed = match changed {
    None => []
    Some(v) => split_ranges(v)
  }
  { path, op: Reply(id~, text~, changed~), }
}

///|
/// `D6:D8,'a,b'!A1` のようにカンマで区切った範囲の並び。`'…'` で囲んだシートの名前の中のカンマでは切らない
/// （シートの名前にカンマを使えるため）。空の範囲は断る。
fn split_ranges(v : String) -> Array[String] raise UsageError {
  let out = []
  let buf = StringBuilder()
  let mut quoted = false
  let flush = () => {
    let t = buf.to_string().trim().to_owned()
    guard t != "" else {
      raise UsageError(
        "bad --changed \{v}: ranges such as D6:D8 or Sheet2!A1, separated by commas",
      )
    }
    out.push(t)
    buf.reset()
  }
  for ch in v {
    if ch == '\'' {
      quoted = !quoted
    }
    if ch == ',' && !quoted {
      flush()
    } else {
      buf.write_char(ch)
    }
  }
  flush()
  out
}

///|
/// サーバーが開いているブックについて、CLI が知る要のあること。
priv struct ServedBook {
  sheets : Array[String]
  date_system : @core.DateSystem
  /// サーバーの今日（1900 年基準のシリアル値）。打った `1/5` のような年を省いた日付をこの年にする。
  /// 古いサーバーで欄が無ければ None で、年を省いた日付は文字になる
  today : Int32?
}

///|
/// GET /api/book の返事から、渡したブック（絶対パス）を開いているサーバーかを確かめる。
fn check_server(book : Json, want : String) -> Result[ServedBook, String] {
  let start = "xcel-serve \{want} を起動してから打つ"
  match book {
    Object(o) =>
      match o.get("path") {
        Some(String(p)) if p == want => {
          let names = []
          if o.get("sheets") is Some(Array(list)) {
            for s in list {
              if s is Object(so) && so.get("name") is Some(String(n)) {
                names.push(n)
              }
            }
          }
          Ok({
            sheets: names,
            date_system: if o.get("date1904") is Some(True) {
              Date1904
            } else {
              Date1900
            },
            today: match o.get("today") {
              Some(Number(n, ..)) => Some(n.to_int())
              _ => None
            },
          })
        }
        Some(String(p)) =>
          Err(
            "動いている xcel-serve は別のブック（\{p}）を開いている。" +
            start,
          )
        _ =>
          Err(
            "動いている xcel-serve はファイルを開いていない（--demo）。" +
            start,
          )
      }
    _ => Err("xcel-serve の返事を読めない。" + start)
  }
}

///|
priv enum Method {
  GET
  POST
}

///|
/// 送る要求（方法, API のパス, 本文）。--sheet を省いた set は、最初のシートに書く。
fn remote_request(
  op : RemoteOp,
  book : ServedBook,
) -> Result[(Method, String, Json?), String] {
  let sheet_name = fn(sheet : String?) -> Result[String, String] {
    match sheet {
      Some(s) => Ok(s)
      None =>
        match book.sheets {
          [first, ..] => Ok(first)
          [] => Err("ブックにシートが無い")
        }
    }
  }
  match op {
    Lines(sheet~, edit~) => {
      let (at, count) = match edit {
        Insert(at~, count~, ..) | Delete(at~, count~, ..) => (at, count)
      }
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      Ok(
        (
          POST,
          @view.line_edit_path(edit),
          Some({
            "sheet": Json::string(name),
            "at": Json::number(at.to_double()),
            "count": Json::number(count.to_double()),
          }),
        ),
      )
    }
    Cells(sheet~, range~, shift~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.CellsBody = { sheet: name, range, shift, base: None, }
      Ok(
        (
          POST,
          @view.cells_edit_path(shift is (Down | Right)),
          Some(body.to_json()),
        ),
      )
    }
    Set(sheet~, target=Key(key~, value~, column~, header~, input~)) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let typed = @view.parse_input(
        input,
        date_system=book.date_system,
        today=book.today,
      )
      let body = @view.keyed_set_json(
        sheet=name,
        key~,
        value~,
        column~,
        entry=typed.entry,
        num_fmt=typed.num_fmt,
        header~,
      )
      Ok((POST, "/api/set", Some(body)))
    }
    Set(sheet~, target=Cells(cells)) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.SetBody = {
        sheet: name,
        cells: cells.map(c => {
          let typed = @view.parse_input(
            c.1,
            date_system=book.date_system,
            today=book.today,
          )
          {
            at: c.0,
            entry: typed.entry,
            expect: None,
            style: typed.num_fmt.map(n => @view.StyleWrite::Typed(n)),
            kind: None,
          }
        }),
        client: "",
        base: None,
        undoes: None,
      }
      Ok((POST, "/api/set", Some(body.to_json())))
    }
    Size(sheet~, axis~, at~, count~, size~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body = @view.SizeBody::single(
        name,
        axis,
        // CLI の高さは人（かエージェント）が決めた高さ
        { at, count, size, expect: None, fit: false, },
        None,
      )
      Ok((POST, @view.size_path(axis), Some(body.to_json())))
    }
    Hidden(sheet~, axis~, at~, count~, hidden~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.HiddenBody = {
        sheet: name,
        axis,
        at,
        count,
        hidden,
        expect: None,
        base: None,
      }
      Ok((POST, @view.hidden_path(axis), Some(body.to_json())))
    }
    Filter(sheet~, filter~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.AutoFilterBody = {
        sheet: name,
        filter,
        rows: None,
        // CLI は条件を全部書いて置くので、今のフィルターと比べない
        expect: None,
        base: None,
      }
      Ok((POST, @view.autofilter_path, Some(body.to_json())))
    }
    Sheet(op~, body~) => Ok((POST, @view.sheet_path(op), Some(body.to_json())))
    Merge(sheet~, op~, range~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.MergeBody = { sheet: name, range, base: None, }
      Ok((POST, @view.merge_path(op), Some(body.to_json())))
    }
    Rule(sheet~, op~, action~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.RuleBody = {
        sheet: name,
        action,
        expect: None,
        base: None,
      }
      Ok((POST, @view.rule_path(op), Some(body.to_json(op))))
    }
    Move(sheet~, from~, to_sheet~, to~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.MoveBody = {
        mv: { from_sheet: name, from, to_sheet: to_sheet.unwrap_or(name), to, },
        restore: [],
        expect: None,
        moved: None,
        client: "",
        base: None,
        undoes: None,
      }
      Ok((POST, "/api/move", Some(body.to_json())))
    }
    Sort(sheet~, range~, keys~, header~, case_sensitive~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.SortBody = {
        sheet: name,
        range,
        how: Keys(keys~, header~, case_sensitive~),
        restore: [],
        client: "",
        base: None,
        undoes: None,
      }
      Ok((POST, "/api/sort", Some(body.to_json())))
    }
    Format(sheet~, range~, patch~, border~) => {
      let name = match sheet_name(sheet) {
        Ok(n) => n
        Err(m) => return Err(m)
      }
      let body : @view.FormatBody = Apply(
        sheet=name,
        range~,
        patch~,
        border~,
        client="",
        base=None,
      )
      Ok((POST, "/api/format", Some(body.to_json())))
    }
    Changes(clear=false) => Ok((GET, "/api/changes", None))
    Changes(clear=true) => Ok((POST, "/api/changes/clear", None))
    Save => Ok((POST, "/api/save", None))
    Comments => Ok((GET, "/api/comments", None))
    Reply(id~, text~, changed~) => {
      let body : Map[String, Json] = {
        "id": Json::string(id),
        "text": Json::string(text),
      }
      if changed.length() > 0 {
        body["changed"] = Json::array(changed.map(r => Json::string(r)))
      }
      Ok((POST, "/api/comment/reply", Some(Json::object(body))))
    }
    Resolve(id~, reopen~) =>
      Ok(
        (
          POST,
          "/api/comment/resolve",
          Some({ "id": Json::string(id), "reopen": Json::boolean(reopen) }),
        ),
      )
  }
}

///|
/// 返事から終了コードを決める。2xx でないか、set で書けなかったセル（skipped）があれば 1。
fn exit_code(status : Int32, reply : Json) -> Int32 {
  if status < 200 || status >= 300 {
    return 1
  }
  match reply {
    Object(o) =>
      match o.get("skipped") {
        Some(Array(list)) if !list.is_empty() => 1
        _ => 0
      }
    _ => 0
  }
}

///|
/// 2xx でない返事は、ほかのコマンドの誤りと同じく標準エラーに出す（docs/agent-guide.md の決まり）。
fn stderr_reply(status : Int32) -> Bool {
  status < 200 || status >= 300
}

///|
/// 渡したブックを開いている xcel-serve。base は `http://127.0.0.1:<ポート>`。
priv struct Server {
  base : String
  headers : Map[@http.CaseInsensitiveString, String]
  served : ServedBook
}

///|
/// path のブックを開いている xcel-serve を探す。トークンが無い、つながらない、返事を読めない、別のブックか --demo を
/// 開いているときは Err（理由と、起動を促す文）。書くコマンドは Err を断り、読むコマンドはファイルを読む。
async fn find_server(path : String) -> Result[Server, String] {
  let want = @local.resolve(path)
  let start = "xcel-serve \{want} を起動してから打つ"
  guard @local.read_token() is Some(token) else {
    return Err(
      "xcel-serve が動いたことが無い（トークンが無い）。" +
      start,
    )
  }
  let base = "http://127.0.0.1:\{@local.port()}"
  let headers : Map[@http.CaseInsensitiveString, String] = Map([])
  headers[@http.CaseInsensitiveString("x-xcel-token")] = token
  let (_, book_body) = @http.get(base + "/api/book", headers~) catch {
    _ =>
      return Err(
        "xcel-serve につながらない（ポート \{@local.port()}）。" +
        start,
      )
  }
  let book = book_body.json() catch {
    _ => return Err("xcel-serve の返事を読めない。" + start)
  }
  match check_server(book, want) {
    Ok(served) => Ok({ base, headers, served, })
    Err(m) => Err(m)
  }
}

///|
/// サーバーを通して実行し、（出す JSON, 終了コード, 標準エラーに出すか）を返す。
/// サーバーにつながらないか、別のブックを開いていれば UsageError。
async fn run_remote(cmd : RemoteCommand) -> (String, Int32, Bool) {
  let server = match find_server(cmd.path) {
    Ok(s) => s
    Err(m) => raise UsageError(m)
  }
  let (meth, path, body) = match remote_request(cmd.op, server.served) {
    Ok(r) => r
    Err(m) => raise UsageError(m)
  }
  let (code, j) = send(server, meth, path, body)
  (j.stringify(), exit_code(code, j), stderr_reply(code))
}

///|
/// サーバーに要求を送り、（状態, 返事の JSON）を返す。途中で切れたか、返事が JSON でなければ UsageError。
async fn send(
  server : Server,
  meth : Method,
  path : String,
  body : Json?,
) -> (Int32, Json) {
  let start = "xcel-serve を起動し直してから打つ"
  let (head, reply) = try {
    match (meth, body) {
      (GET, _) => @http.get(server.base + path, headers=server.headers)
      (POST, Some(j)) =>
        @http.post_json(server.base + path, j, headers=server.headers)
      (POST, None) =>
        @http.post_text(server.base + path, "", headers=server.headers)
    }
  } catch {
    _ =>
      raise UsageError(
        "xcel-serve との通信が途中で切れた（ポート \{@local.port()}）。" +
        start,
      )
  }
  let j = reply.json() catch {
    _ =>
      raise UsageError("xcel-serve の返事を読めない（\{head.code}）")
  }
  (head.code, j)
}

///|
/// 読むコマンドを、path のブックを開いている xcel-serve の今の値で答える。（出す JSON, 終了コード, 標準エラーに出すか）。
/// そういうサーバーが無ければ None（呼ぶ側がファイルを読む）。サーバーが見つかった後の誤り（通信が切れた、
/// --today がサーバーの今日と違う）は UsageError で、ファイルへは逃げない。
async fn run_read(
  path : String,
  query : @view.ReadQuery,
  today : Int32?,
) -> (String, Int32, Bool)? {
  guard find_server(path) is Ok(server) else { return None }
  if today_mismatch(server.served.today, today) is Some(m) {
    raise UsageError(m)
  }
  let (code, j) = send(server, POST, "/api/read", Some(query.to_json()))
  let (exit, to_stderr) = read_exit(query, code, j)
  Some((j.stringify(), exit, to_stderr))
}

///|
/// POST /api/read の（状態, 返事）から（終了コード, 標準エラーに出すか）。断った返事は標準エラーに出して 1、
/// check が循環を見つけた返事は標準出力に出して 1（ファイルで読んだときと同じ）。
fn read_exit(
  query : @view.ReadQuery,
  status : Int32,
  reply : Json,
) -> (Int32, Bool) {
  if stderr_reply(status) {
    (1, true)
  } else if @view.read_failed(query, reply) {
    (1, false)
  } else {
    (0, false)
  }
}

///|
/// --today が、サーバーが TODAY() に使う日（GET /api/book の today を check_server が読んだもの。1900 年基準のシリアル値）と違えば、断る理由。
/// サーバーの Calc は起動した日で計算しているので、別の日では評価できない。
fn today_mismatch(served : Int32?, today : Int32?) -> String? {
  guard today is Some(want) else { return None }
  let restart = "--today を外すか、XCEL_TODAY=yyyy-mm-dd を付けて xcel-serve を起動し直す"
  match served {
    Some(day) if day == want => None
    Some(day) => {
      let text = match @core.serial_to_datetime(day.to_double()) {
        Some(d) => d.to_iso().split("T").next().unwrap_or("").to_owned()
        None => day.to_string()
      }
      Some(
        "xcel-serve は TODAY() を \{text} で計算している。" + restart,
      )
    }
    None =>
      Some("xcel-serve が TODAY() に使う日が分からない。" + restart)
  }
}
