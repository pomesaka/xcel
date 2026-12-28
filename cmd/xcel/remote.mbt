///|
/// 動いている xcel-serve を通すコマンド（コマンドの表で Kind が ThroughServer のもの）。
/// 書き込みはサーバーの 1 点を通すので、CLI はファイルを直に書かない。サーバーが無ければ断る。
priv enum RemoteOp {
  /// シートの上の操作。sheet を省けばブックの最初のシート（ServedBook::sheet_name）
  OnSheet(sheet~ : String?, write~ : SheetWrite)
  /// シートの足し、名前の変更、削除。本文はそのまま送る
  SheetEdit(op~ : @view.SheetOp, body~ : @view.SheetBody)
  Changes(clear~ : Bool)
  Save
  /// 開いているブックの名前を、同じフォルダの name に変える（xlsx とコメントのファイルを一緒に動かすのはサーバー）
  RenameBook(name~ : String)
  Comments
  /// changed は Claude が返事の前に変えた範囲（`D6:D8` か `シート!D6:D8`）。読むのはサーバー
  Reply(id~ : String, text~ : String, changed~ : Array[String])
  Resolve(id~ : String, reopen~ : Bool)
  /// xcel fix。sheet を省けばブックの全部のシート（ほかのコマンドと違い、最初のシートで埋めない）
  Fix(@view.FixBody)
}

///|
/// 1 つのシートの上の操作。シートの名前は OnSheet が持つ。
priv enum SheetWrite {
  /// 書く先と、打ったままの文字。ブックの日付の基準が分かってから @view.parse_input で読む
  Set(SetTarget)
  /// 行か列の挿入と削除。送る先の口は @view.line_route が編集から決める。drop_comments は削除の --drop-comments
  Lines(@core.LineEdit, drop_comments~ : Bool)
  /// セルの挿入か削除。shift が down か right なら挿入（@view.CellsBody）。drop_comments は削除の --drop-comments
  Cells(range~ : @core.Range, shift~ : @core.CellShift, drop_comments~ : Bool)
  /// 行の高さか列の幅。size が None なら既定に戻す
  Size(axis~ : @core.Axis, at~ : Int32, count~ : Int32, size~ : Double?)
  /// 行の高さか列の幅を中身に合わせる（サーバーが文字の幅を見積もる）
  Fit(axis~ : @core.Axis, at~ : Int32, count~ : Int32)
  /// 行か列を隠すか見せる
  Hidden(axis~ : @core.Axis, at~ : Int32, count~ : Int32, hidden~ : Bool)
  /// オートフィルターを置くか外す（None）
  Filter(@core.AutoFilter?)
  /// 行と列を固定するか外す（None）
  Freeze(@core.Freeze?)
  /// 結合か解除
  Merge(op~ : @view.MergeOp, range~ : @core.Range)
  /// 入力規則か条件付き書式の規則を足す、置き換える、消す
  Rule(op~ : @view.RuleOp, action~ : @view.RuleAction)
  /// 範囲を動かす（切り取りと貼り付け）。to_sheet が None なら同じシート
  Move(from~ : @core.Range, to_sheet~ : String?, to~ : @core.CellRef)
  /// 範囲の行を鍵で並べ替える
  Sort(
    range~ : @core.Range,
    keys~ : Array[@core.SortKey],
    header~ : Bool,
    case_sensitive~ : Bool,
  )
  /// 範囲の文字の値のセルで、find を replacement に置き換える
  Replace(
    range~ : @core.Range,
    find~ : String,
    replacement~ : String,
    dry_run~ : Bool,
  )
  /// 範囲の書式を変える
  Format(
    range~ : @core.Range,
    patch~ : @core.FormatPatch,
    border~ : @core.RangeBorder?,
  )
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
  // 空の文字と {} は同じ誤り（引数でも標準入力でも）
  guard text.trim() != "" else { raise UsageError("--cells が空") }
  let j = parse_json_arg("--cells が", text)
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
  out.sort_by((a, b) => Compare::compare(a.0, b.0))
  out
}

///|
priv struct RemoteCommand {
  path : String
  op : RemoteOp
}

///|
/// サーバーを通すコマンドの、引数を読んだ結果。
priv enum RemoteParse {
  /// そのまま送れる
  Ready(RemoteCommand)
  /// `set --cells -`。標準入力の JSON を読んでから送る（stdin_set）。送る段の型には現れない
  CellsFromStdin(path~ : String, sheet~ : String?)
}

///|
/// サーバーを通すコマンド（Kind が ThroughServer）の引数を解釈する。
fn parse_remote(
  name : String,
  rest : Array[String],
) -> RemoteParse raise UsageError {
  if name == "set" {
    parse_set(rest)
  } else {
    Ready(parse_command_op(name, rest))
  }
}

///|
/// set の引数を解釈する。`--cells -` なら標準入力を待つ形（CellsFromStdin）。
fn parse_set(rest : Array[String]) -> RemoteParse raise UsageError {
  let name = "set"
  let bad = () => UsageError(usage_of(name))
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
    if cells == "-" {
      return CellsFromStdin(path~, sheet~)
    }
    return Ready({
      path,
      op: OnSheet(sheet~, write=Set(Cells(parse_set_cells(cells)))),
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
      Ready({ path, op: OnSheet(sheet~, write=Set(target)), })
    }
    (None, None, [path, a1, input]) if flags.get("header-rows") is None => {
      // 番地は Excel と同じく小文字でも受ける
      guard @core.CellRef::parse(a1.to_upper()) is Some(at) else {
        raise UsageError("not a cell address: " + a1)
      }
      Ready({ path, op: OnSheet(sheet~, write=Set(Cells([(at, input)]))), })
    }
    _ => raise bad()
  }
}

///|
/// 行と列とセルの挿入と削除のコマンドが受ける切り替え。--drop-comments は削除だけが受ける（挿入では何も消えない）。
fn delete_switches(name : String) -> Array[String] {
  match name {
    "delete-rows" | "delete-cols" | "delete-cells" => ["drop-comments"]
    _ => []
  }
}

///|
/// set のほかの、サーバーを通すコマンドの引数を解釈する。
fn parse_command_op(
  name : String,
  rest : Array[String],
) -> RemoteCommand raise UsageError {
  let bad = () => UsageError(usage_of(name))
  match name {
    "insert-rows" | "delete-rows" | "insert-cols" | "delete-cols" => {
      let (pos, flags) = parse_flags(
        rest,
        ["sheet"],
        switches=delete_switches(name),
      )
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
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Lines(edit, drop_comments=flags.has("drop-comments")),
        ),
      }
    }
    "insert-cells" | "delete-cells" => {
      let (pos, flags) = parse_flags(
        rest,
        ["sheet", "shift"],
        switches=delete_switches(name),
      )
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける（サーバーの parse_cells_body と同じ）
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      let op : @view.LineOp = if name == "insert-cells" {
        Insert
      } else {
        Delete
      }
      guard flags.get("shift") is Some(s) else {
        raise UsageError(
          match op {
            Insert => "--shift down か --shift right を付ける"
            Delete => "--shift up か --shift left を付ける"
          },
        )
      }
      let shift = match @view.parse_shift(s, op) {
        Ok(x) => x
        Err(m) => raise UsageError(m)
      }
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Cells(range~, shift~, drop_comments=flags.has("drop-comments")),
        ),
      }
    }
    "row-height" | "col-width" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, lines, size] else { raise bad() }
      let axis : @core.Axis = if name == "row-height" { Rows } else { Cols }
      let (first, last) = parse_line_range(axis, lines)
      if size == "fit" {
        return {
          path,
          op: OnSheet(
            sheet=flags.get("sheet"),
            write=Fit(axis~, at=first, count=last - first + 1),
          ),
        }
      }
      let size = if size == "default" {
        None
      } else {
        // 10 進の数だけを受ける（1e3 や 0x10 は断る）。上限はサーバーが確かめる
        guard size != "" &&
          size.iter().all(c => (c >= '0' && c <= '9') || c == '.') else {
          raise UsageError("bad size \{size}: a number, default or fit")
        }
        Some(@string.parse_double(size)) catch {
          _ => raise UsageError("bad size \{size}: a number, default or fit")
        }
      }
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Size(axis~, at=first, count=last - first + 1, size~),
        ),
      }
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
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Hidden(axis~, at=first, count=last - first + 1, hidden~),
        ),
      }
    }
    "filter" => {
      let (pos, flags) = parse_flags(rest, ["sheet"], switches=["clear"])
      let filter = match (pos, flags.has("clear")) {
        ([_], true) => None
        ([_, text], false) => {
          let j = parse_json_arg("フィルターが", text)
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
      {
        path: pos[0],
        op: OnSheet(sheet=flags.get("sheet"), write=Filter(filter)),
      }
    }
    "freeze" => {
      let (pos, flags) = parse_flags(rest, ["sheet"], switches=["clear"])
      let freeze : @core.Freeze? = match (pos, flags.has("clear")) {
        ([_], true) => None
        ([_, rows], false) =>
          Some({ rows: freeze_count("行", rows), cols: 0, })
        ([_, rows, cols], false) =>
          Some({
            rows: freeze_count("行", rows),
            cols: freeze_count("列", cols),
          })
        _ => raise bad()
      }
      guard !(freeze is Some({ rows: 0, cols: 0, })) else {
        raise UsageError(
          "行も列も 0。固定を外すなら --clear を使う",
        )
      }
      {
        path: pos[0],
        op: OnSheet(sheet=flags.get("sheet"), write=Freeze(freeze)),
      }
    }
    "add-sheet" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, sheet_name] else { raise bad() }
      {
        path,
        op: SheetEdit(op=AddSheet, body=Add(name=sheet_name, base=None)),
      }
    }
    "rename-sheet" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, sheet, sheet_name] else { raise bad() }
      {
        path,
        op: SheetEdit(
          op=RenameSheet,
          body=Rename(sheet~, name=sheet_name, base=None),
        ),
      }
    }
    "delete-sheet" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, sheet] else { raise bad() }
      { path, op: SheetEdit(op=DeleteSheet, body=Delete(sheet~, base=None)), }
    }
    "move-sheet" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, sheet, at] else { raise bad() }
      // 位置は xcel sheets の並びの番号（1 から）。口の to は 0 から数えるので 1 を引く
      let n = @string.parse_int(at, radix=10) catch {
        _ => raise UsageError("not a sheet position (1 or more): " + at)
      }
      guard n >= 1 else {
        raise UsageError("not a sheet position (1 or more): " + at)
      }
      {
        path,
        op: SheetEdit(op=MoveSheet, body=Move(sheet~, to=n - 1, base=None)),
      }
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
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Move(from~, to_sheet=flags.get("to-sheet"), to~),
        ),
      }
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
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Sort(
            range~,
            keys~,
            header=flags.has("header"),
            case_sensitive=flags.has("case-sensitive"),
          ),
        ),
      }
    }
    "merge" | "unmerge" => {
      let (pos, flags) = parse_flags(rest, ["sheet"])
      guard pos is [path, r] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(r.to_upper()) is Some(range) else {
        raise UsageError("not a range: " + r)
      }
      let op : @view.MergeOp = if name == "merge" { Merge } else { Unmerge }
      { path, op: OnSheet(sheet=flags.get("sheet"), write=Merge(op~, range~)), }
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
          {
            path,
            op: OnSheet(
              sheet=flags.get("sheet"),
              write=Rule(op~, action=Delete(i)),
            ),
          }
        }
        (false, [path, text]) => {
          let rule = parse_json_arg("規則が", text)
          guard rule is Object(_) else {
            raise UsageError("規則は JSON のオブジェクトで書く")
          }
          let action : @view.RuleAction = match at {
            Some(i) => Replace(i, rule)
            None => Add(rule)
          }
          {
            path,
            op: OnSheet(sheet=flags.get("sheet"), write=Rule(op~, action~)),
          }
        }
        _ => raise bad()
      }
    }
    "format" => {
      let (pos, flags) = parse_flags(
        rest,
        [
          "sheet", "num-fmt", "fill", "color", "align", "valign", "border", "line",
          "border-color",
        ],
        switches=[
          "bold", "no-bold", "wrap", "no-wrap", "underline", "no-underline",
        ],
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
      let underline = match
        (flags.has("underline"), flags.has("no-underline")) {
        (true, true) =>
          raise UsageError(
            "--underline と --no-underline は一緒に使えない",
          )
        (true, false) => Some(true)
        (false, true) => Some(false)
        (false, false) => None
      }
      let font_color = match flags.get("color") {
        Some(c) =>
          match @view.parse_font_color(c) {
            Some(x) => Some(x)
            None => raise UsageError("--color は #RRGGBB か none: \{c}")
          }
        None => None
      }
      let fill = match flags.get("fill") {
        Some(f) =>
          match @view.parse_fill(f) {
            Some(x) => Some(x)
            None => raise UsageError("--fill は #RRGGBB か none: \{f}")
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
      let vertical = match flags.get("valign") {
        Some(v) =>
          match @view.parse_valign(v) {
            Some(x) => Some(x)
            None => raise UsageError("bad --valign \{v}: top, center or bottom")
          }
        None => None
      }
      let patch : @core.FormatPatch = {
        ..@core.FormatPatch::none(),
        // --num-fmt は書式の文字だけ（"0" は番号でなく、整数の書式の文字）
        num_fmt: flags.get("num-fmt").map(c => @core.NumFmtSpec::Code(c)),
        bold,
        fill,
        horizontal,
        vertical,
        wrap,
        font_color,
        underline,
      }
      // 名前と色の綴りの検査と、border の無い line と border-color は、本文と同じ @view.parse_range_border で断る
      let border = match
        @view.parse_range_border(
          flags.get("border"),
          flags.get("line"),
          flags.get("border-color"),
        ) {
        Ok(b) => b
        Err(m) => raise UsageError(m)
      }
      guard border is Some(_) || patch != @core.FormatPatch::none() else {
        raise UsageError(
          "--num-fmt、--bold、--no-bold、--fill、--color、--underline、--no-underline、--align、--valign、--wrap、--no-wrap、--border のどれかを渡す",
        )
      }
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Format(range~, patch~, border~),
        ),
      }
    }
    "changes" => {
      let (pos, flags) = parse_flags(rest, [], switches=["clear"])
      guard pos is [path] else { raise bad() }
      { path, op: Changes(clear=flags.has("clear")), }
    }
    "save" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      { path, op: Save, }
    }
    "rename-book" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path, name] else { raise bad() }
      { path, op: RenameBook(name~), }
    }
    "comments" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      { path, op: Comments, }
    }
    "reply" => {
      let (pos, flags) = parse_flags(rest, ["changed"])
      guard pos is [path, id, text] else { raise bad() }
      reply_command(path, id, text, flags.get("changed"))
    }
    "fix" => {
      let (pos, flags) = parse_flags(
        rest,
        ["sheet", "rule", "range", "max-col-chars", "height-slack"],
        switches=["dry-run"],
      )
      guard pos is [path] else { raise bad() }
      guard flags.get("rule") is Some(names) else {
        raise UsageError("--rule で直す規則の名前を書く（a,b）")
      }
      let j : Map[String, Json] = {
        "rules": Json::array(
          names.split(",").map(n => Json::string(n.to_owned())).collect(),
        ),
        "dry_run": Json::boolean(flags.has("dry-run")),
      }
      if flags.get("sheet") is Some(s) {
        j["sheet"] = Json::string(s)
      }
      // 番地は Excel と同じく小文字でも受ける
      if flags.get("range") is Some(r) {
        j["range"] = Json::string(r.to_upper())
      }
      // 規則と range の検査は、サーバーと同じ parse_fix_body で、つなぐ前に断る
      let limits = layout_limits(flags)
      match @view.parse_fix_body(Json::object(j)) {
        Ok(body) => { path, op: Fix({ ..body, limits, }), }
        Err(m) => raise UsageError(m)
      }
    }
    "replace" => {
      let (pos, flags) = parse_flags(rest, ["sheet"], switches=["dry-run"])
      guard pos is [path, a1, find, replacement] else { raise bad() }
      // 番地は Excel と同じく小文字でも受ける
      guard @core.Range::parse(a1.to_upper()) is Some(range) else {
        raise UsageError("bad <範囲> \{a1}: A1:H20 の形")
      }
      // 探す語と置き換える語の検査は、サーバーと同じ replace_terms_error で、つなぐ前に断る
      if @view.replace_terms_error(find, replacement) is Some(m) {
        raise UsageError(m)
      }
      {
        path,
        op: OnSheet(
          sheet=flags.get("sheet"),
          write=Replace(
            range~,
            find~,
            replacement~,
            dry_run=flags.has("dry-run"),
          ),
        ),
      }
    }
    "resolve" => {
      let (pos, flags) = parse_flags(rest, [], switches=["reopen"])
      guard pos is [path, id] else { raise bad() }
      { path, op: Resolve(id~, reopen=flags.has("reopen")), }
    }
    // 届かない。表の ThroughServer の名前は、どれも上で読む（テストの「表のどのコマンドも…」が止める）
    _ =>
      abort(
        "表の ThroughServer の名前を parse_remote が読まない: " +
        name,
      )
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
  /// サーバーの今日（1900 年基準のシリアル値）。打った `1/5` のような年を省いた日付をこの年にする
  today : Int32
  /// サーバーが名乗ったビルドの印（/api/book の build）。名乗らない前の版は None
  build : String?
}

///|
/// 渡したブックを開いている xcel-serve が見つからなかった訳。中身は、利用者に出す理由と直し方の文。
priv enum NoServer {
  /// 動いているサーバーが無いか、別のブックか --demo を開いている。読むコマンドはファイルを読む
  Absent(String)
  /// そのブックを開いたサーバーがあるかもしれないか、どのサーバーの値が今の値かを決められない。読むコマンドもファイルへ
  /// 逃げずに断る（保存していない編集の抜けた値を返さないため）。/api/book の返事を読めない（xcel と xcel-serve の版の
  /// 食い違い）、同じブックを 2 つのサーバーが開いている、XCEL_PORT がポートとして読めない、のどれか
  Refused(String)
}

///|
fn NoServer::message(self : NoServer) -> String {
  match self {
    Absent(m) | Refused(m) => m
  }
}

///|
/// 動いているサーバーの記録をブック want（resolve の形）で探した結果 lookup から、つなぐポートか、見つからない訳。
fn lookup_port(
  want : String,
  lookup : @local.ServerLookup,
) -> Result[Int32, NoServer] {
  let start = "xcel-serve \{want} を起動してから打つ"
  match lookup {
    Found(s) => Ok(s.port)
    Duplicated(list) =>
      Err(
        Refused(
          "\{want} を \{list.length()} 台の xcel-serve（ポート \{list.map(s => s.port.to_string()).join("、")}）が開いている。" +
          "どれに書くかを決められないので、1 台を残して止めてから打つ",
        ),
      )
    Missing([]) => Err(Absent("xcel-serve が動いていない。" + start))
    Missing(list) => {
      let near = list.filter_map(s => {
        s.book
        .bind(b => other_book(want, b))
        .map(name => "\{name}（ポート \{s.port}）")
      })
      let rest = list.length() - near.length()
      let open = match (near, rest) {
        ([], n) =>
          "動いている \{n} 台は、ほかのフォルダのブックか --demo か前の版を開いている"
        (near, 0) =>
          "同じフォルダで開いているのは \{near.join("、")}"
        (near, n) =>
          "同じフォルダで開いているのは \{near.join("、")}。ほかに \{n} 台が動いている"
      }
      Err(
        Absent(
          "\{want} を開いている xcel-serve が無い。\{open}。" + start,
        ),
      )
    }
  }
}

///|
/// ほかのサーバーが開いたブック other を、want を探した人に見せる名前。want と同じフォルダならファイル名、違えば None
/// （見せない）。
/// WHY ほかのフォルダのパスを出さない: 断りの文はエージェントの出力に載り、コミットや報告に写されることがある。
/// ほかのセッションが開いた取引先のファイル名を、関わりの無い作業に持ち込まない。同じフォルダは、want を渡した人が
/// もう知っている置き場なので、打ち間違い（a.xlsx と a2.xlsx）に気づけるように名前を出す。
fn other_book(want : String, other : String) -> String? {
  guard want.rev_find("/") is Some(i) && other.rev_find("/") is Some(j) else {
    return None
  }
  if want[:i] == other[:j] {
    Some(other[j + 1:].to_owned())
  } else {
    None
  }
}

///|
/// ブック want を開いた xcel-serve を待つポート。XCEL_PORT があればそれ（env_port）、無ければ動いているサーバーに聞いて
/// 探す（asked_port）。
/// WHY XCEL_PORT を先にする: 人が選んだポートを記録より信じる。違うブックを開いたポートなら check_server が断るので、
/// 取り違えて別のブックに書くことはない。
async fn server_port(want : String, token : String) -> Result[Int32, NoServer] {
  match env_port(@local.port_override()) {
    Ok(Some(p)) => Ok(p)
    Ok(None) =>
      asked_port(want, @local.ask_servers(@local.running_servers(), token))
    Err(no) => Err(no)
  }
}

///|
/// XCEL_PORT を読んだ結果 read（@local.port_override）から、つなぐポート。付いていなければ Ok(None)（サーバーに聞いて探す）、
/// 読めなければ Refused（打った人が指したサーバーが分からないので、読むコマンドも断る）。
fn env_port(read : Result[Int32?, String]) -> Result[Int32?, NoServer] {
  read.map_err(m => Refused(m))
}

///|
/// 動いているサーバーに開いたブックを聞いた結果 asked から、want を開いたサーバーのポート（lookup_port）。
/// 見つからず、返事を読めなかったサーバーがあれば Refused。そのサーバーが want を開いているかもしれないので、
/// 読むコマンドもファイルへ逃げない。
fn asked_port(
  want : String,
  asked : @local.AskedServers,
) -> Result[Int32, NoServer] {
  match lookup_port(want, @local.lookup_server(asked.servers, want)) {
    Err(Absent(_)) if asked.unreadable is [port, ..] =>
      Err(unreadable_book("ポート \{port}"))
    r => r
  }
}

///|
/// /api/book の返事を読めないときの文。m は読めなかった訳。
fn unreadable_book(m : String) -> NoServer {
  Refused(
    "xcel-serve の返事を読めない（\{m}）。xcel と xcel-serve を同じ版でビルドし直し、xcel-serve を起動し直す",
  )
}

///|
/// GET /api/book の返事から、渡したブック（絶対パス）を開いているサーバーかを確かめる。
fn check_server(book : Json, want : String) -> Result[ServedBook, NoServer] {
  let start = "xcel-serve \{want} を起動してから打つ"
  match @view.BookReply::of_json(book) {
    Ok({ path: Some(p), sheets, date1904, today, build, .. }) if p == want =>
      Ok({
        build,
        sheets: sheets.map(s => s.name),
        date_system: if date1904 {
          Date1904
        } else {
          Date1900
        },
        today,
      })
    Ok({ path: Some(p), .. }) => {
      let other = match other_book(want, p) {
        Some(name) => "別のブック（同じフォルダの \{name}）"
        None => "ほかのフォルダのブック"
      }
      Err(
        Absent(
          "動いている xcel-serve は\{other}を開いている。" + start,
        ),
      )
    }
    Ok({ path: None, .. }) =>
      Err(
        Absent(
          "動いている xcel-serve はファイルを開いていない（--demo）。" +
          start,
        ),
      )
    Err(m) => Err(unreadable_book(m))
  }
}

///|
/// 送る要求（口, 本文）。シートの上の操作は、シートの名前を 1 回だけ引いてから sheet_request で組む。
fn remote_request(
  op : RemoteOp,
  book : ServedBook,
) -> Result[(@view.Route, Json?), String] {
  match op {
    OnSheet(sheet~, write~) =>
      book.sheet_name(sheet).bind(name => sheet_request(name, write, book))
    SheetEdit(op~, body~) => Ok((Sheets(op), Some(body.to_json())))
    Changes(clear=false) => Ok((Changes, None))
    Changes(clear=true) => Ok((ChangesClear, None))
    Save => Ok((Save, None))
    RenameBook(name~) => Ok((BookRename, Some({ "name": Json::string(name) })))
    Comments => Ok((Comments, None))
    Reply(id~, text~, changed~) => {
      let body : Map[String, Json] = {
        "id": Json::string(id),
        "text": Json::string(text),
      }
      if changed.length() > 0 {
        body["changed"] = Json::array(changed.map(r => Json::string(r)))
      }
      Ok((Comment(Reply), Some(Json::object(body))))
    }
    Fix(body) => Ok((Fix, Some(body.to_json())))
    Resolve(id~, reopen~) =>
      Ok(
        (
          Comment(Resolve),
          Some({ "id": Json::string(id), "reopen": Json::boolean(reopen) }),
        ),
      )
  }
}

///|
/// --sheet を省けばブックの最初のシート。シートの無いブックなら Err。
fn ServedBook::sheet_name(
  self : ServedBook,
  sheet : String?,
) -> Result[String, String] {
  match sheet {
    Some(s) => Ok(s)
    None =>
      match self.sheets {
        [first, ..] => Ok(first)
        [] => Err("ブックにシートが無い")
      }
  }
}

///|
/// シート name の上の操作 write の要求（方法, API のパス, 本文）。set は、ブックの日付の基準と今日で打った文字を読む。
fn sheet_request(
  name : String,
  write : SheetWrite,
  book : ServedBook,
) -> Result[(@view.Route, Json?), String] {
  match write {
    Lines(edit, drop_comments~) => {
      let body : @view.RowsBody = {
        sheet: name,
        edit,
        base: None,
        deleted: None,
        drop_comments,
      }
      Ok((@view.line_route(edit), Some(body.to_json())))
    }
    Cells(range~, shift~, drop_comments~) => {
      let body : @view.CellsBody = {
        sheet: name,
        range,
        shift,
        base: None,
        drop_comments,
      }
      Ok((ShiftCells(@view.LineOp::of_shift(shift)), Some(body.to_json())))
    }
    Set(Key(key~, value~, column~, header~, input~)) => {
      let typed = @view.parse_input(
        input,
        date_system=book.date_system,
        today=Some(book.today),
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
      Ok((Set, Some(body)))
    }
    Set(Cells(cells)) => {
      let body : @view.SetBody = {
        sheet: name,
        cells: cells.map(c => {
          let typed = @view.parse_input(
            c.1,
            date_system=book.date_system,
            today=Some(book.today),
          )
          {
            at: c.0,
            entry: typed.entry,
            expect: None,
            style: typed.num_fmt.map(n => @view.StyleWrite::Typed(n)),
            kind: None,
          }
        }),
        base: None,
        undoes: None,
      }
      Ok((Set, Some(body.to_json())))
    }
    Size(axis~, at~, count~, size~) => {
      let body = @view.SizeBody::single(
        name,
        axis,
        // CLI の高さは人（かエージェント）が決めた高さ
        { at, count, to: { size, expect: None, fit: false, }, },
        None,
      )
      Ok((Size(axis), Some(body.to_json())))
    }
    Fit(axis~, at~, count~) => {
      let body : @view.FitBody = { sheet: name, at, count, base: None, }
      Ok((Fit(axis), Some(body.to_json())))
    }
    Hidden(axis~, at~, count~, hidden~) => {
      let body : @view.HiddenBody = {
        sheet: name,
        axis,
        at,
        count,
        hidden,
        expect: None,
        base: None,
      }
      Ok((Hidden(axis), Some(body.to_json())))
    }
    Filter(filter) => {
      let body : @view.AutoFilterBody = {
        sheet: name,
        filter,
        rows: None,
        // CLI は条件を全部書いて置くので、今のフィルターと比べない
        expect: None,
        base: None,
      }
      Ok((AutoFilter, Some(body.to_json())))
    }
    Freeze(freeze) => {
      // CLI は固定の数を全部書いて置くので、今の固定と比べない
      let body : @view.FreezeBody = {
        sheet: name,
        freeze,
        expect: None,
        base: None,
      }
      Ok((Freeze, Some(body.to_json())))
    }
    Merge(op~, range~) => {
      let body : @view.MergeBody = { sheet: name, range, base: None, }
      Ok((Merge(op), Some(body.to_json())))
    }
    Rule(op~, action~) => {
      let body : @view.RuleBody = {
        sheet: name,
        action,
        expect: None,
        base: None,
      }
      Ok((Rules(op), Some(body.to_json(op))))
    }
    Move(from~, to_sheet~, to~) => {
      let body : @view.MoveBody = {
        mv: { from_sheet: name, from, to_sheet: to_sheet.unwrap_or(name), to, },
        restore: [],
        expect: None,
        moved: None,
        base: None,
        undoes: None,
      }
      Ok((Move, Some(body.to_json())))
    }
    Sort(range~, keys~, header~, case_sensitive~) => {
      let body : @view.SortBody = {
        sheet: name,
        range,
        how: Keys(keys~, header~, case_sensitive~),
        restore: [],
        base: None,
        undoes: None,
      }
      Ok((Sort, Some(body.to_json())))
    }
    Replace(range~, find~, replacement~, dry_run~) => {
      let body : @view.ReplaceBody = {
        sheet: name,
        range,
        find,
        replacement,
        dry_run,
        base: None,
      }
      Ok((Replace, Some(body.to_json())))
    }
    Format(range~, patch~, border~) => {
      let body : @view.FormatBody = Apply(
        sheet=name,
        range~,
        patch~,
        border~,
        base=None,
      )
      Ok((Format, Some(body.to_json())))
    }
  }
}

///|
/// `set --cells -` を、標準入力のバイト列（stdin）を読んだ番地と文字の並びで送る形にする。
/// UTF-8 でなければ断る（サーバーの body_of_bytes と同じく、壊れたバイトを U+FFFD にして書かない）。
fn stdin_set(
  path : String,
  sheet : String?,
  stdin : Bytes,
) -> RemoteCommand raise UsageError {
  // 先頭の BOM は落とす（Windows のエディタやツールが付ける。付けたまま JSON に渡すと、見分けにくい誤りになる）
  let text = @utf8.decode(stdin, ignore_bom=true) catch {
    _ => raise UsageError("--cells -: 標準入力を UTF-8 で読めない")
  }
  { path, op: OnSheet(sheet~, write=Set(Cells(parse_set_cells(text)))), }
}

///|
/// 引数を読んだ結果を送る。`set --cells -` は、サーバーを探す前に標準入力を読む（誤りはつなぐ前に断る）。
async fn run_remote_parse(p : RemoteParse) -> (String, Int32, Bool) {
  match p {
    Ready(cmd) => run_remote(cmd)
    CellsFromStdin(path~, sheet~) =>
      run_remote(stdin_set(path, sheet, @stdio.stdin.read_all()))
  }
}

///|
/// 返事から終了コードを決める。2xx でないか、set で書けなかったセル（skipped）があれば 1。replace は置き換えたセルが無くても 1。
fn exit_code(route : @view.Route, status : Int32, reply : Json) -> Int32 {
  if status < 200 || status >= 300 {
    return 1
  }
  // fix の skipped は直さないと決めたセル（組み直せない表示の形式など）で、書き込みの失敗は failed に分けて返る
  if route is Fix {
    return match reply {
      Object(o) if o.get("failed") is Some(Array(list)) && !list.is_empty() => 1
      _ => 0
    }
  }
  // replace は、1 つも置き換えなかったとき（当たらない、当たったのが全部置き換えないセル）か、set が書けなかったセルが
  // あれば 1。置き換えないと決めたセル（式、こぼれた先、文字でない値）だけなら 0（fix の skipped と同じ）。
  // 置き換えたセルを読む式の値にも語が出るので、それで 1 にすると、うまくいった置き換えのたびに 1 になる。dry_run でも同じ
  if route is Replace {
    return match @view.ReplaceReply::of_json(reply) {
      Ok(r) if !r.replaced.is_empty() && r.set.skipped.is_empty() => 0
      _ => 1
    }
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
/// 手元の xcel-serve につなぐ先。base は `http://127.0.0.1:<ポート>`、headers はトークン。
/// ブックを通すコマンドとチャネルが同じに作る。
priv struct ServerConn {
  base : String
  headers : Map[@http.CaseInsensitiveString, String]
}

///|
/// 引数の JSON を読む。読めなければ「<subject> JSON でない（位置と種類）」の誤り（json_error_at）。
/// subject は「--cells が」のように、助詞まで含めた主語。
fn parse_json_arg(subject : String, text : String) -> Json raise UsageError {
  @json.parse(text) catch {
    e => raise UsageError("\{subject} JSON でない（\{json_error_at(e)}）")
  }
}

///|
/// JSON の読めなかった位置と種類。入力の字は入れない（打った値はブックの値で、誤りの文とログに残さない）。
/// WHY 文から読む: ParseError は構成子で分けると「抽象になる」警告になり、位置を返す関数も無い（1.0.0-rc1）。
/// 文の形は「<種類> … at line <行>, column <0 からの列>」（json/types.mbt の Show）
fn json_error_at(e : @json.ParseError) -> String {
  let text = e.to_string()
  // 位置を持たない種類
  if text.has_prefix("Unexpected end") {
    return "途中で終わっている"
  }
  // 位置を持つ種類（文の頭）と、その名前
  let kinds = [
    ("Invalid character", "読めない字"),
    ("Invalid number", "読めない数"),
    ("Invalid escape", "読めない逃がし"),
  ]
  guard kinds.search_by(k => text.has_prefix(k.0)) is Some(i) else {
    return "読めない"
  }
  let kind = kinds[i].1
  let int = (v : String) => Some(@string.parse_int(v)) catch { _ => None }
  guard text.rev_find(" at line ") is Some(at) &&
    text[at + 9:].to_owned().split(", column ").to_array() is [l, c] &&
    int(l.to_owned()) is Some(line) &&
    int(c.to_owned()) is Some(column) else {
    return kind
  }
  "\{line} 行 \{column + 1} 字めに\{kind}"
}

///|
/// トークンが無い（サーバーが一度も動いていない）ときの断りの文。start は起動の仕方。
fn no_token(start : String) -> String {
  "xcel-serve が動いたことが無い（トークンが無い）。" + start
}

///|
/// 手元のトークンから port につなぐ先を作る。サーバーが一度も動いていない（トークンが無い）なら None（no_token）。
async fn ServerConn::load(port~ : Int32) -> ServerConn? {
  guard @local.read_token() is Some(token) else { return None }
  Some(ServerConn::at(port, token))
}

///|
/// port の xcel-serve に token でつなぐ先。
fn ServerConn::at(port : Int32, token : String) -> ServerConn {
  {
    base: "http://127.0.0.1:\{port}",
    headers: Map([(@http.CaseInsensitiveString("x-xcel-token"), token)]),
  }
}

///|
/// 渡したブックを開いている xcel-serve。
priv struct Server {
  /// 待っているポート（断りの文に出す）
  port : Int32
  conn : ServerConn
  served : ServedBook
}

///|
/// path のブックを開いている xcel-serve を探す（つなぐポートは server_port）。トークンが無い、そのブックを開いたサーバーが
/// 無い、つながらない、つないだサーバーが別のブックか --demo を開いているとき（PID が使い回された古い記録も）は
/// Err(Absent)。返事を読めない、同じブックを 2 つが開いている、XCEL_PORT が読めないときは Err(Refused)。
/// 書くコマンドはどちらも断り、読むコマンドは Absent ならファイルを読む。
async fn find_server(path : String) -> Result[Server, NoServer] {
  let want = @local.resolve(path)
  let start = "xcel-serve \{want} を起動してから打つ"
  guard @local.read_token() is Some(token) else {
    return Err(Absent(no_token(start)))
  }
  let port = match server_port(want, token) {
    Ok(p) => p
    Err(no) => return Err(no)
  }
  let conn = ServerConn::at(port, token)
  let (_, book_body) = @http.get(
    conn.base + @view.Route::Book.path(),
    headers=conn.headers,
  ) catch {
    _ =>
      return Err(
        Absent(
          "xcel-serve につながらない（ポート \{port}）。" + start,
        ),
      )
  }
  let book = book_body.json() catch {
    _ => return Err(unreadable_book("JSON でない"))
  }
  match check_server(book, want) {
    Ok(served) => Ok({ port, conn, served, })
    Err(m) => Err(m)
  }
}

///|
/// サーバーのビルドが CLI と違っても送ってよい操作か。読むだけの操作と保存だけが送ってよい。
/// WHY 保存を通す: 違うビルドのサーバーは起動し直すことになり、起動し直すと保存していない人の変更が消える。
/// 保存は画面の ⌘S と同じことをするだけで、前の版のサーバーでも危なくない。
fn RemoteOp::allowed_on_other_build(self : RemoteOp) -> Bool {
  match self {
    Save | Comments | Changes(clear=false) => true
    _ => false
  }
}

///|
/// サーバーが名乗った印 served と、CLI と組になる xcel-serve の印 paired（@local.paired_server_build）を比べ、
/// 違えば何が違うかの文。同じなら None。名乗らない（None）サーバーは違うとみなす。
fn build_mismatch(
  port : Int32,
  served : String?,
  paired : Result[String, String],
) -> String? {
  match (served, paired) {
    (_, Err(path)) =>
      Some(
        "この xcel と組になる xcel-serve \{path} を読めず、ポート \{port} の xcel-serve とビルドを比べられない",
      )
    (None, _) =>
      Some(
        "ポート \{port} の xcel-serve は、ビルドの印を名乗らない前の版で動いている",
      )
    (Some(s), Ok(p)) if s == p => None
    (Some(s), Ok(p)) =>
      Some(
        "ポート \{port} の xcel-serve は、この xcel と違うビルドで動いている（印はサーバーが \{s}、組の xcel-serve が \{p}。起動した後に入れ直したか、別の置き場のビルド）",
      )
  }
}

///|
/// server のビルドが CLI と違えば、allowed が偽なら断り（UsageError）、真なら標準エラーに {"warning"} を 1 行出して続ける。
/// 書き込みは全部 run_remote を通り、そこで止める。読むコマンドと shot は知らせるだけ（今の値はサーバーにしか無い）。
/// WHY 書く前に止める: 前の版のサーバーは、CLI が送った本文の欄（delete-rows の drop_comments）を読み捨て、未解決の
/// コメントのある行を断らずに消した。書いた後に気づいても戻せない。
fn check_build(
  server : Server,
  book : String,
  allowed~ : Bool,
) -> Unit raise UsageError {
  guard build_mismatch(
      server.port,
      server.served.build,
      @local.paired_server_build(),
    )
    is Some(what) else {
    return
  }
  if allowed {
    let j : Json = {
      "warning": Json::string(
        what +
        "。答えはそのサーバーの今の値。xcel-serve \{book} を起動し直すと揃う",
      ),
    }
    eprintln(j.stringify())
  } else {
    raise UsageError(
      what +
      "。書き込みは送っていない。保存していない変更があれば xcel save か画面で保存してから、xcel-serve \{book} を起動し直して打つ",
    )
  }
}

///|
/// サーバーを通して実行し、（出す JSON, 終了コード, 標準エラーに出すか）を返す。
/// サーバーにつながらないか、別のブックを開いているか、ビルドが違えば（check_build）UsageError。
async fn run_remote(cmd : RemoteCommand) -> (String, Int32, Bool) {
  let server = match find_server(cmd.path) {
    Ok(s) => s
    Err(no) => raise UsageError(no.message())
  }
  check_build(server, cmd.path, allowed=cmd.op.allowed_on_other_build())
  let (route, body) = match remote_request(cmd.op, server.served) {
    Ok(r) => r
    Err(m) => raise UsageError(m)
  }
  let (code, j) = send(server, route, body)
  (j.stringify(), exit_code(route, code, j), stderr_reply(code))
}

///|
/// サーバーに要求を送り、（状態, 返事の JSON）を返す。途中で切れたか、返事が JSON でなければ UsageError。
async fn send(
  server : Server,
  route : @view.Route,
  body : Json?,
  query~ : Array[(String, String)] = [],
) -> (Int32, Json) {
  let start = "xcel-serve を起動し直してから打つ"
  let path = route.url(query)
  let (head, reply) = try {
    match (route.verb(), body) {
      (Get, _) =>
        @http.get(server.conn.base + path, headers=server.conn.headers)
      (Post, Some(j)) =>
        @http.post_json(server.conn.base + path, j, headers=server.conn.headers)
      (Post, None) =>
        @http.post_text(
          server.conn.base + path,
          "",
          headers=server.conn.headers,
        )
    }
  } catch {
    _ =>
      raise UsageError(
        "xcel-serve との通信が途中で切れた（ポート \{server.port}）。" +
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
/// そういうサーバーが無ければ None（呼ぶ側がファイルを読む）。サーバーの返事を読めないとき（版の食い違い）と、
/// サーバーが見つかった後の誤り（通信が切れた、--today がサーバーの今日と違う）は UsageError で、ファイルへは逃げない。
async fn run_read(
  path : String,
  query : @view.ReadQuery,
  today : Int32?,
) -> (String, Int32, Bool)? {
  let server = match find_server(path) {
    Ok(s) => s
    Err(Absent(_)) => return None
    Err(Refused(m)) => raise UsageError(m)
  }
  if today_mismatch(server.served.today, today) is Some(m) {
    raise UsageError(m)
  }
  check_build(server, path, allowed=true)
  let (code, j) = send(server, Read, Some(query.to_json()))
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
fn today_mismatch(served : Int32, today : Int32?) -> String? {
  guard today is Some(want) && want != served else { return None }
  let restart = "--today を外すか、XCEL_TODAY=yyyy-mm-dd を付けて xcel-serve を起動し直す"
  let text = match @core.serial_to_datetime(served.to_double()) {
    Some(d) => d.to_iso().split("T").next().unwrap_or("").to_owned()
    None => served.to_string()
  }
  Some("xcel-serve は TODAY() を \{text} で計算している。" + restart)
}

///|
/// xcel freeze の行か列（what）の数。0 以上の整数。
fn freeze_count(what : String, s : String) -> Int32 raise UsageError {
  parse_index(what, s) catch {
    _ => raise UsageError("\{what}の数 \{s}: 0 以上の整数を書く")
  }
}
