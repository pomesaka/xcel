///|
/// 引数を解釈したコマンド。
#derive(Eq, Debug)
enum Command {
  Sheets(path~ : String)
  Read(path~ : String, sheet~ : String?, range~ : String?)
  Resave(input~ : String, output~ : String)
}

///|
/// コマンドが読むブックのパス。
fn Command::input(self : Command) -> String {
  match self {
    Sheets(path~) | Read(path~, ..) => path
    Resave(input~, ..) => input
  }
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
let usage : String = "usage: xcel <sheets|read|resave> …  (see docs/agent-guide.md)"

///|
/// 引数（コマンドの名前から）を解釈する。余った引数、知らないフラグ、値の無いフラグ、
/// 同じフラグの重複は断る。
fn parse_command(args : Array[String]) -> Command raise UsageError {
  guard args is [name, .. rest] else { raise UsageError(usage) }
  match name {
    "sheets" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise UsageError("usage: xcel sheets <book>") }
      Sheets(path~)
    }
    "read" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "range"])
      guard pos is [path] else {
        raise UsageError("usage: xcel read <book> [--sheet S] [--range A1:Z99]")
      }
      Read(path~, sheet=flags.get("sheet"), range=flags.get("range"))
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
/// 位置の引数と、値を取るフラグ（`--name value` か `--name=value`）に分ける。
fn parse_flags(
  args : ArrayView[String],
  known : Array[String],
) -> (Array[String], Map[String, String]) raise UsageError {
  let pos = []
  let flags : Map[String, String] = Map([])
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    i += 1
    guard a.strip_prefix("--") is Some(body) else {
      pos.push(a)
      continue
    }
    let (name, value) = match body.split_once("=") {
      Some((n, v)) => (n.to_owned(), v.to_owned())
      None => {
        guard i < args.length() else {
          raise UsageError("--\{body} needs a value")
        }
        i += 1
        (body.to_owned(), args[i - 1])
      }
    }
    guard known.contains(name) else {
      raise UsageError("unknown flag --\{name}")
    }
    guard !flags.contains(name) else {
      raise UsageError("--\{name} given twice")
    }
    flags[name] = value
  }
  (pos, flags)
}

///|
/// コマンドを、読んだブックのバイト列に対して実行する。
fn execute(command : Command, input : Bytes) -> Output raise {
  let book = @xlsx.Book::open(input)
  match command {
    Sheets(..) => { stdout: sheets_json(book).stringify(), file: None, }
    Read(sheet~, range~, ..) =>
      { stdout: read_json(book, sheet, range).stringify(), file: None, }
    Resave(output~, ..) => {
      let out = book.save()
      {
        stdout: Json::object({
          "in": Json::number(input.length().to_double()),
          "out": Json::number(out.length().to_double()),
          "same": Json::boolean(input == out),
        }).stringify(),
        file: Some((output, out)),
      }
    }
  }
}
