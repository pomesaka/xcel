///|
/// 引数を解釈したコマンド。行の番号は Excel の 1 から数える綴りを、ここで 0 からの番号に直して持つ。
#derive(Eq, Debug)
enum Command {
  Sheets(path~ : String)
  Read(
    path~ : String,
    sheet~ : String?,
    range~ : @core.Range?,
    with_empty_formulas~ : Bool,
  )
  Table(
    path~ : String,
    sheet~ : String?,
    header~ : @view.HeaderRows?,
    range~ : @core.Range?,
  )
  Cf(
    path~ : String,
    sheet~ : String?,
    range~ : @core.Range?,
    header_row~ : Int32?,
    today~ : Int32?,
  )
  Validations(path~ : String, sheet~ : String?, today~ : Int32?)
  DiffKeyed(
    a~ : String,
    b~ : String,
    sheet~ : String?,
    key~ : String,
    header~ : @view.HeaderRows?,
  )
  DiffPositional(a~ : String, b~ : String)
  Dump(path~ : String)
  Resave(input~ : String, output~ : String)
}

///|
/// コマンドが読むブックのパス。
fn Command::inputs(self : Command) -> Array[String] {
  match self {
    Sheets(path~)
    | Read(path~, ..)
    | Table(path~, ..)
    | Cf(path~, ..)
    | Validations(path~, ..)
    | Dump(path~) => [path]
    DiffKeyed(a~, b~, ..) | DiffPositional(a~, b~) => [a, b]
    Resave(input~, ..) => [input]
  }
}

///|
/// 式を評価するコマンドが、--today を省いたか。省いたら、呼ぶ側が手元の日付を渡す。
fn Command::needs_today(self : Command) -> Bool {
  self is (Cf(today=None, ..) | Validations(today=None, ..))
}

///|
/// 実行の結果。標準出力に出す文字と、書き出すファイル。
struct Output {
  stdout : String
  file : (String, Bytes)?
}

///|
/// 誤りのある使い方。終了コード 1 と、標準エラーの `{"error": …}` にする。
suberror UsageError {
  UsageError(String)
}

///|
/// 標準エラーに出す 1 行。
fn error_json(e : Error) -> String {
  let message = match e {
    UsageError(m) => m
    other => "\{other}"
  }
  Json::object({ "error": Json::string(message) }).stringify()
}

///|
let usage : String = "usage: xcel <sheets|read|table|cf|validations|diff|dump|resave> …  (see docs/agent-guide.md)"

///|
/// 解釈したフラグ。値を取るフラグと、値を取らないフラグ（スイッチ）。
priv struct Flags {
  values : Map[String, String]
  switches : Array[String]
}

///|
fn Flags::get(self : Flags, name : String) -> String? {
  self.values.get(name)
}

///|
fn Flags::has(self : Flags, name : String) -> Bool {
  self.switches.contains(name)
}

///|
/// 引数（コマンドの名前から）を解釈する。余った引数、知らないフラグ、値の無いフラグ、
/// 同じフラグの重複、矛盾する指定は断る。
fn parse_command(args : Array[String]) -> Command raise UsageError {
  guard args is [name, .. rest] else { raise UsageError(usage) }
  match name {
    "sheets" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise UsageError("usage: xcel sheets <book>") }
      Sheets(path~)
    }
    "read" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "range"], switches=[
        "with-empty-formulas",
      ])
      guard pos is [path] else {
        raise UsageError(
          "usage: xcel read <book> [--sheet S] [--range A1:Z99] [--with-empty-formulas]",
        )
      }
      Read(
        path~,
        sheet=flags.get("sheet"),
        range=parse_range(flags.get("range")),
        with_empty_formulas=flags.has("with-empty-formulas"),
      )
    }
    "table" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "header-rows", "range"])
      guard pos is [path] else {
        raise UsageError(
          "usage: xcel table <book> [--sheet S] [--header-rows N|N:M] [--range A1:Z99]",
        )
      }
      Table(
        path~,
        sheet=flags.get("sheet"),
        header=parse_header_rows(flags.get("header-rows")),
        range=parse_range(flags.get("range")),
      )
    }
    "cf" => {
      let (pos, flags) = parse_flags(rest, [
        "sheet", "range", "header-row", "today",
      ])
      guard pos is [path] else {
        raise UsageError(
          "usage: xcel cf <book> [--sheet S] [--range A1:Z99] [--header-row N] [--today yyyy-mm-dd]",
        )
      }
      Cf(
        path~,
        sheet=flags.get("sheet"),
        range=parse_range(flags.get("range")),
        header_row=flags.get("header-row").map(s => parse_row("header-row", s)),
        today=flags.get("today").map(parse_today),
      )
    }
    "validations" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "today"])
      guard pos is [path] else {
        raise UsageError(
          "usage: xcel validations <book> [--sheet S] [--today yyyy-mm-dd]",
        )
      }
      Validations(
        path~,
        sheet=flags.get("sheet"),
        today=flags.get("today").map(parse_today),
      )
    }
    "diff" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "key", "header-rows"])
      guard pos is [a, b] else {
        raise UsageError(
          "usage: xcel diff <a> <b> [--sheet S --key 見出し [--header-rows N|N:M]]",
        )
      }
      match flags.get("key") {
        Some(key) =>
          DiffKeyed(
            a~,
            b~,
            sheet=flags.get("sheet"),
            key~,
            header=parse_header_rows(flags.get("header-rows")),
          )
        None => {
          // キーの無い比べ方はブック全体を位置で比べるので、シートと見出しの指定は使い道が無い。
          guard flags.get("sheet") is None && flags.get("header-rows") is None else {
            raise UsageError("--sheet and --header-rows need --key")
          }
          DiffPositional(a~, b~)
        }
      }
    }
    "dump" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise UsageError("usage: xcel dump <book>") }
      Dump(path~)
    }
    "resave" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [input, output] else {
        raise UsageError("usage: xcel resave <in> <out>")
      }
      Resave(input~, output~)
    }
    _ => raise UsageError(usage)
  }
}

///|
/// 位置の引数と、値を取るフラグ（`--name value` か `--name=value`）、値を取らないフラグ（`--name`）に分ける。
/// 名前を先に確かめるので、知らないフラグは値の有無に依らず "unknown flag" で断る。
/// `--` で始まる引数は、フラグの値として受けない（`--sheet --range A1` は値の欠け）。
fn parse_flags(
  args : ArrayView[String],
  known : Array[String],
  switches~ : Array[String] = [],
) -> (Array[String], Flags) raise UsageError {
  let pos = []
  let values : Map[String, String] = Map([])
  let on = []
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    i += 1
    guard a.strip_prefix("--") is Some(body) else {
      pos.push(a)
      continue
    }
    let (name, inline) = match body.split_once("=") {
      Some((n, v)) => (n.to_owned(), Some(v.to_owned()))
      None => (body.to_owned(), None)
    }
    if switches.contains(name) {
      guard inline is None else { raise UsageError("--\{name} takes no value") }
      guard !on.contains(name) else {
        raise UsageError("--\{name} given twice")
      }
      on.push(name)
      continue
    }
    guard known.contains(name) else {
      raise UsageError("unknown flag --\{name}")
    }
    let value = match inline {
      Some(v) => v
      None => {
        guard i < args.length() && !args[i].has_prefix("--") else {
          raise UsageError("--\{name} needs a value")
        }
        i += 1
        args[i - 1]
      }
    }
    guard !values.contains(name) else {
      raise UsageError("--\{name} given twice")
    }
    values[name] = value
  }
  (pos, { values, switches: on, })
}

///|
fn parse_range(s : String?) -> @core.Range? raise UsageError {
  match s {
    None => None
    Some(s) =>
      match @core.Range::parse(s) {
        Some(r) => Some(r)
        None => raise UsageError("bad --range \{s}")
      }
  }
}

///|
/// Excel の 1 から数える行の番号を、0 からの番号にする。
fn parse_row(flag : String, s : StringView) -> Int32 raise UsageError {
  let n = Some(@string.parse_int(s)) catch { _ => None }
  guard n is Some(n) && n >= 1 && n <= @core.MAX_ROWS else {
    raise UsageError("bad --\{flag} \{s}: a row number from 1")
  }
  n - 1
}

///|
/// `N` か `N:M`（N <= M）。
fn parse_header_rows(s : String?) -> @view.HeaderRows? raise UsageError {
  guard s is Some(s) else { return None }
  let (first, last) = match s.split_once(":") {
    Some((a, b)) => (parse_row("header-rows", a), parse_row("header-rows", b))
    None => {
      let r = parse_row("header-rows", s)
      (r, r)
    }
  }
  guard first <= last else {
    raise UsageError("bad --header-rows \{s}: the first row is after the last")
  }
  Some({ first, last, })
}

///|
/// `yyyy-mm-dd` をシリアル値にする。実在しない日付（2 月 30 日など）は断る。
fn parse_today(s : String) -> Int32 raise UsageError {
  let bad = UsageError("bad --today \{s}: yyyy-mm-dd")
  guard s.split("-").to_array() is [y, m, d] &&
    y.length() == 4 &&
    m.length() == 2 &&
    d.length() == 2 else {
    raise bad
  }
  let num = fn(v : StringView) raise UsageError {
    @string.parse_int(v) catch {
      _ => raise bad
    }
  }
  let (y, m, d) = (num(y), num(m), num(d))
  guard @core.date_to_serial(y, m, d) is Some(serial) &&
    @core.serial_to_date(serial) is Some(date) &&
    date == { year: y, month: m, day: d, } else {
    raise bad
  }
  serial
}

///|
/// コマンドを実行する。read はパスからブックのバイト列を引く関数、today は TODAY() のシリアル値
/// （--today を省いたコマンドに使う）。ファイルの読み書きはしない。
fn execute(
  command : Command,
  read : (String) -> Bytes raise,
  today~ : Int32 = 0,
) -> Output raise {
  let open_book = (path : String) => @xlsx.Book::open(read(path))
  let json = (j : Json) => { stdout: j.stringify(), file: None, }
  match command {
    Sheets(path~) => json(sheets_json(open_book(path)))
    Read(path~, sheet~, range~, with_empty_formulas~) =>
      json(read_json(open_book(path), sheet, range, with_empty_formulas))
    Table(path~, sheet~, header~, range~) =>
      json(table_json(open_book(path), sheet, header, range))
    Cf(path~, sheet~, range~, header_row~, today=t) =>
      json(
        cf_json(open_book(path), sheet, range, header_row, t.unwrap_or(today)),
      )
    Validations(path~, sheet~, today=t) =>
      json(validations_json(open_book(path), sheet, t.unwrap_or(today)))
    DiffKeyed(a~, b~, sheet~, key~, header~) =>
      json(diff_keyed_json(open_book(a), open_book(b), sheet, key, header))
    DiffPositional(a~, b~) =>
      json(diff_positional_json(open_book(a), open_book(b)))
    Dump(path~) => { stdout: @view.dump(open_book(path).workbook), file: None, }
    Resave(input~, output~) => {
      let bytes = read(input)
      let out = @xlsx.Book::open(bytes).save()
      {
        stdout: Json::object({
          "in": Json::number(bytes.length().to_double()),
          "out": Json::number(out.length().to_double()),
          "same": Json::boolean(bytes == out),
        }).stringify(),
        file: Some((output, out)),
      }
    }
  }
}
