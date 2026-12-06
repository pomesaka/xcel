///|
/// `xcel table` の出力の形。
#derive(Eq, Debug)
enum TableFormat {
  /// 見出しと値の JSON（agent-guide の「表の読み方」）。
  Values
  /// xwb のボードに貼る表の要素（`--as xwb`）。セルは表示の文字。
  Xwb
}

///|
/// 引数を解釈したコマンド。行の番号は Excel の 1 から数える綴りを、ここで 0 からの番号に直して持つ。
#derive(Eq, Debug)
enum Command {
  /// `--help`。コマンドの名前を渡せば、そのコマンドの使い方。
  Help(String?)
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
    key~ : String?,
    format~ : TableFormat,
  )
  Cf(
    path~ : String,
    sheet~ : String?,
    range~ : @core.Range?,
    header_row~ : Int32?,
    rule~ : Int32?,
    today~ : Int32?,
  )
  /// 検索。sheet を省けば全部のシート
  Find(path~ : String, sheet~ : String?, query~ : @view.FindQuery)
  /// `cf --rules`。規則そのものの一覧
  CfRules(path~ : String, sheet~ : String?)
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
  /// 直さないと壊れたままのもの（今は循環参照）を出す
  Check(path~ : String)
  Resave(input~ : String, output~ : String)
}

///|
/// コマンドが読むブックのパス。
fn Command::inputs(self : Command) -> Array[String] {
  match self {
    Help(_) => []
    Sheets(path~)
    | Read(path~, ..)
    | Find(path~, ..)
    | Table(path~, ..)
    | Cf(path~, ..)
    | CfRules(path~, ..)
    | Validations(path~, ..)
    | Dump(path~)
    | Check(path~) => [path]
    DiffKeyed(a~, b~, ..) | DiffPositional(a~, b~) => [a, b]
    Resave(input~, ..) => [input]
  }
}

///|
/// 呼ぶ側が手元の今日の日付を渡す要があるか。式を評価するコマンド（cf、validations）で --today を省いたときと、
/// 値を読むコマンドが計算の結果の無い式を計算して埋めるときに使う。
fn Command::needs_today(self : Command) -> Bool {
  match self {
    Help(_) | Sheets(..) | Resave(..) | CfRules(..) => false
    Cf(today~, ..) | Validations(today~, ..) => today is None
    Read(..)
    | Find(..)
    | Table(..)
    | DiffKeyed(..)
    | DiffPositional(..)
    | Dump(..)
    | Check(..) => true
  }
}

///|
/// 実行の結果。標準出力に出す文字と、書き出すファイル。
struct Output {
  stdout : String
  file : (String, Bytes)?
  /// 終了コードを 1 にするか。出力は標準出力に出す（xcel check が壊れたものを見つけたとき）
  failed : Bool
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
/// コマンドの一覧。(名前, 使い方, 1 行の説明)。--help と、引数の誤りの文が使う。
let commands : Array[(String, String, String)] = [
  (
    "sheets", "xcel sheets <book>", "シートの一覧（名前、使っている範囲、種類、見え方、固定）",
  ),
  (
    "read", "xcel read <book> [--sheet S] [--range A1:Z99] [--with-empty-formulas]",
    "セルの値、表示の文字、式、結合、隠れた行と列、オートフィルター",
  ),
  (
    "find", "xcel find <book> <文字> [--sheet S] [--formulas] [--case] [--whole]",
    "文字を含むセル（既定は表示の文字、--formulas は式と入れた値）。--case は大文字小文字を区別し、--whole はセル全体の一致",
  ),
  (
    "table", "xcel table <book> [--sheet S] [--header-rows N|N:M] [--range A1:Z99] [--key 見出し] [--as xwb]",
    "見出し付きの表として読む",
  ),
  (
    "cf", "xcel cf <book> [--sheet S] [--range A1:Z99] [--header-row N] [--rule P] [--today yyyy-mm-dd] | xcel cf <book> --rules [--sheet S]",
    "条件付き書式の塗り（ガントの棒と、全行に同じく出る帯）。--rules は規則そのもの",
  ),
  (
    "validations", "xcel validations <book> [--sheet S] [--today yyyy-mm-dd]", "入力規則と選択肢",
  ),
  (
    "diff", "xcel diff <a> <b> [--key 見出し [--sheet S] [--header-rows N|N:M]]",
    "2 つの版の差分。--key でキーの欄の値で行を対応させる",
  ),
  (
    "dump", "xcel dump <book>", "ブック全体を 1 セル 1 行のテキストにする",
  ),
  (
    "check", "xcel check <book>", "直さないと壊れたままのもの（循環参照）",
  ),
  (
    "resave", "xcel resave <in> <out>", "読んで何も変えずに書く（往復の確かめ）",
  ),
  (
    "set", "xcel set <book> [--sheet S] <A1> <値|=式> | xcel set <book> [--sheet S] --key 見出し=値 --column 見出し [--header-rows N|N:M] <値|=式>",
    "動いている xcel-serve を通して 1 つのセルに書く（'12 は文字の 12）。--key は、キーの欄がその値の行の、--column の欄に書く",
  ),
  (
    "format", "xcel format <book> [--sheet S] <A1:B2> [--num-fmt 書式] [--bold|--no-bold] [--fill #RRGGBB|none] [--align general|left|center|right]",
    "動いている xcel-serve を通して、範囲のセルの書式（表示の形式、太字、塗り、横の揃え）を変える。渡した項目だけ変える",
  ),
  (
    "row-height", "xcel row-height <book> [--sheet S] <行>[:<行>] <高さ|default>",
    "動いている xcel-serve を通して、行の高さ（ポイント、409 まで）を変える。default でシートの既定の高さに戻す",
  ),
  (
    "col-width", "xcel col-width <book> [--sheet S] <列>[:<列>] <幅|default>",
    "動いている xcel-serve を通して、列の幅（文字の幅、255 まで）を変える。default でシートの既定の幅に戻す",
  ),
  (
    "hide-rows", "xcel hide-rows <book> [--sheet S] <行>[:<行>]", "動いている xcel-serve を通して、行を隠す。SUBTOTAL と AGGREGATE を計算し直す",
  ),
  (
    "show-rows", "xcel show-rows <book> [--sheet S] <行>[:<行>]", "動いている xcel-serve を通して、隠れた行を見せる。SUBTOTAL と AGGREGATE を計算し直す",
  ),
  (
    "hide-cols", "xcel hide-cols <book> [--sheet S] <列>[:<列>]", "動いている xcel-serve を通して、列を隠す。式の値は変わらない",
  ),
  (
    "show-cols", "xcel show-cols <book> [--sheet S] <列>[:<列>]", "動いている xcel-serve を通して、隠れた列を見せる。式の値は変わらない",
  ),
  (
    "filter", "xcel filter <book> [--sheet S] '<JSON>' | --clear", "動いている xcel-serve を通して、オートフィルターを置いて条件を当て、行の隠れを作り直す。--clear で外して行を見せる",
  ),
  (
    "add-sheet", "xcel add-sheet <book> <名前>", "動いている xcel-serve を通して、空のシートを末尾に足す",
  ),
  (
    "rename-sheet", "xcel rename-sheet <book> <シート> <新しい名前>", "動いている xcel-serve を通して、シートの名前を変える。ブック中の式と名前の定義のシートの名前も書き換える",
  ),
  (
    "delete-sheet", "xcel delete-sheet <book> <シート>", "動いている xcel-serve を通して、シートを消す。ほかの式でこのシートを指す参照は #REF! になる",
  ),
  (
    "merge", "xcel merge <book> [--sheet S] <範囲>", "動いている xcel-serve を通して、範囲を結合する。左上のほかのセルに値か式があれば断る",
  ),
  (
    "unmerge", "xcel unmerge <book> [--sheet S] <範囲>", "動いている xcel-serve を通して、範囲に掛かる結合を全部外す",
  ),
  (
    "set-validation", "xcel set-validation <book> [--sheet S] [--index N] '<規則の JSON>'",
    "動いている xcel-serve を通して、入力規則を足す（--index で置き換える）。JSON は xcel validations の規則 1 つと同じ形",
  ),
  (
    "delete-validation", "xcel delete-validation <book> [--sheet S] --index N", "動いている xcel-serve を通して、入力規則を消す",
  ),
  (
    "set-cf", "xcel set-cf <book> [--sheet S] [--priority P] '<規則の JSON>'",
    "動いている xcel-serve を通して、条件付き書式の規則を足す（--priority で置き換える）。JSON は xcel cf --rules の規則 1 つと同じ形",
  ),
  (
    "delete-cf", "xcel delete-cf <book> [--sheet S] --priority P", "動いている xcel-serve を通して、条件付き書式の規則を消す",
  ),
  (
    "insert-rows", "xcel insert-rows <book> [--sheet S] <行> [<行の数>]", "動いている xcel-serve を通して、<行> の前に行を足す。式の参照、結合、条件付き書式などもずらす",
  ),
  (
    "delete-rows", "xcel delete-rows <book> [--sheet S] <行> [<行の数>]", "動いている xcel-serve を通して、<行> から行を消す。消えたセルを指す参照は #REF! になる",
  ),
  (
    "insert-cols", "xcel insert-cols <book> [--sheet S] <列> [<列の数>]", "動いている xcel-serve を通して、<列>（C のような列の文字）の前に列を足す。式の参照、結合、条件付き書式などもずらす",
  ),
  (
    "delete-cols", "xcel delete-cols <book> [--sheet S] <列> [<列の数>]", "動いている xcel-serve を通して、<列> から列を消す。消えたセルを指す参照は #REF! になる",
  ),
  (
    "move", "xcel move <book> [--sheet S] [--to-sheet T] <範囲> <先の左上>",
    "動いている xcel-serve を通して、範囲を動かす（Excel の切り取りと貼り付け）。動いたセルを指す式は動いた先を指し、上書きしたセルを指す参照は #REF! になる",
  ),
  (
    "sort", "xcel sort <book> [--sheet S] <範囲> --key <列>[:desc][,<列>[:desc]...] [--header] [--case-sensitive]",
    "動いている xcel-serve を通して、範囲の行を列の鍵で並べ替える（Excel のデータの並べ替え）。--header で 1 行目を並べない。隠れた行は動かさない。動いた式の相対の参照は行と一緒にずれ、範囲の外の式は変えない",
  ),
  (
    "changes", "xcel changes <book> [--clear]", "人が画面で変えたセルの一覧。--clear で返してから記録を消す",
  ),
  (
    "save", "xcel save <book>", "動いている xcel-serve の変更をファイルに書く",
  ),
  (
    "comments", "xcel comments <book>", "人がセルや範囲に付けたコメントの一覧（動いている xcel-serve を通す）",
  ),
  (
    "reply", "xcel reply <book> <コメントの id> <本文>", "コメントに返事を書く（xcel-serve を通す）",
  ),
  (
    "resolve", "xcel resolve <book> <コメントの id> [--reopen]", "コメントを解決済みにする。--reopen で戻す（xcel-serve を通す）",
  ),
  (
    "channels", "xcel channels", "xcel-serve につながっている Claude Code のチャネル",
  ),
  (
    "channel", "xcel channel [--root フォルダ]", "Claude Code のチャネルとして動く（.mcp.json から起動される）",
  ),
]

///|
/// コマンドの使い方の 1 行。
fn usage_of(name : String) -> String {
  match commands.search_by(c => c.0 == name) {
    Some(i) => "usage: " + commands[i].1
    None => usage
  }
}

///|
let usage : String = "usage: xcel <sheets|read|find|table|cf|validations|diff|dump|resave|set|format|row-height|col-width|hide-rows|show-rows|hide-cols|show-cols|filter|merge|unmerge|set-validation|delete-validation|set-cf|delete-cf|add-sheet|rename-sheet|delete-sheet|insert-rows|delete-rows|insert-cols|delete-cols|move|sort|changes|save|comments|reply|resolve|channels|channel> …  (xcel --help)"

///|
/// --help の文。
fn help_text(name : String?) -> String {
  let lines = []
  match name.bind(n => commands.search_by(c => c.0 == n)) {
    Some(i) => {
      lines.push(commands[i].1)
      lines.push("  " + commands[i].2)
    }
    None => {
      lines.push(
        "xcel: Excel 互換の表計算の CLI。出力は JSON（dump はテキスト）。詳しくは docs/agent-guide.md",
      )
      for c in commands {
        lines.push("  " + c.1)
        lines.push("      " + c.2)
      }
    }
  }
  lines.join("\n")
}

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
/// 同じフラグの重複、矛盾する指定は断る。`--help` は、ほかの引数に依らず使い方を返す。
fn parse_command(args : Array[String]) -> Command raise UsageError {
  let known = (name : String) => commands.search_by(c => c.0 == name) is Some(_)
  match args {
    ["--help" | "-h" | "help"] => return Help(None)
    ["help" | "--help" | "-h", name] if known(name) => return Help(Some(name))
    [name, .. rest] if known(name) && rest.contains("--help") =>
      return Help(Some(name))
    _ => ()
  }
  guard args is [name, .. rest] else { raise UsageError(usage) }
  let bad = () => UsageError(usage_of(name))
  match name {
    "sheets" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Sheets(path~)
    }
    "read" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "range"], switches=[
        "with-empty-formulas",
      ])
      guard pos is [path] else { raise bad() }
      Read(
        path~,
        sheet=flags.get("sheet"),
        range=parse_range(flags.get("range")),
        with_empty_formulas=flags.has("with-empty-formulas"),
      )
    }
    "find" => {
      let (pos, flags) = parse_flags(rest, ["sheet"], switches=[
        "formulas", "case", "whole",
      ])
      guard pos is [path, text] else { raise bad() }
      let on = (b : Bool) => if b { Some("1") } else { None }
      let query = @view.parse_find_query(k => {
        match k {
          "q" => Some(text)
          "in" => if flags.has("formulas") { Some("formulas") } else { None }
          "case" => on(flags.has("case"))
          "whole" => on(flags.has("whole"))
          _ => None
        }
      })
      match query {
        Ok(query) => Find(path~, sheet=flags.get("sheet"), query~)
        Err(e) => raise UsageError(e)
      }
    }
    "table" => {
      let (pos, flags) = parse_flags(rest, [
        "sheet", "header-rows", "range", "key", "as",
      ])
      guard pos is [path] else { raise bad() }
      let format = match flags.get("as") {
        None => Values
        Some("xwb") => Xwb
        Some(other) => raise UsageError("bad --as \{other}: only xwb")
      }
      Table(
        path~,
        sheet=flags.get("sheet"),
        header=parse_header_rows(flags.get("header-rows")),
        range=parse_range(flags.get("range")),
        key=flags.get("key"),
        format~,
      )
    }
    "cf" => {
      let (pos, flags) = parse_flags(
        rest,
        ["sheet", "range", "header-row", "rule", "today"],
        switches=["rules"],
      )
      guard pos is [path] else { raise bad() }
      if flags.has("rules") {
        for f in ["range", "header-row", "rule", "today"] {
          guard flags.get(f) is None else {
            raise UsageError(
              "--rules は --\{f} と一緒に使えない（--rules は評価しない）",
            )
          }
        }
        return CfRules(path~, sheet=flags.get("sheet"))
      }
      Cf(
        path~,
        sheet=flags.get("sheet"),
        range=parse_range(flags.get("range")),
        header_row=flags.get("header-row").map(s => parse_row("header-row", s)),
        rule=flags.get("rule").map(s => parse_count("rule", s)),
        today=flags.get("today").map(parse_today),
      )
    }
    "validations" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "today"])
      guard pos is [path] else { raise bad() }
      Validations(
        path~,
        sheet=flags.get("sheet"),
        today=flags.get("today").map(parse_today),
      )
    }
    "diff" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "key", "header-rows"])
      guard pos is [a, b] else { raise bad() }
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
      guard pos is [path] else { raise bad() }
      Dump(path~)
    }
    "check" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Check(path~)
    }
    "resave" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [input, output] else { raise bad() }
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
/// 列の文字（`C`、`AB`。小文字も読む）を、0 からの列の番号にする。
fn parse_col(s : StringView) -> Int32 raise UsageError {
  guard @core.letters_to_col(s.to_owned().to_upper()) is Some(col) else {
    raise UsageError("bad column \{s}")
  }
  col
}

///|
/// Excel の 1 から数える行の番号を、0 からの番号にする。
fn parse_row(flag : String, s : StringView) -> Int32 raise UsageError {
  match @view.parse_row_number(s) {
    Some(n) => n
    None => raise UsageError("bad --\{flag} \{s}: a row number from 1")
  }
}

///|
/// `N` か `N:M`（N <= M）。
fn parse_header_rows(s : String?) -> @view.HeaderRows? raise UsageError {
  guard s is Some(s) else { return None }
  match @view.HeaderRows::parse(s) {
    Ok(h) => Some(h)
    Err(BadRow(t)) =>
      raise UsageError("bad --header-rows \{t}: a row number from 1")
    Err(Reversed) =>
      raise UsageError(
        "bad --header-rows \{s}: the first row is after the last",
      )
  }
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
    guard v.iter().all(c => c >= '0' && c <= '9') else { raise bad }
    @string.parse_int(v, radix=10) catch {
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
/// 10 進の数字だけの 0 以上の数（入力規則の index）。
fn parse_index(flag : String, s : StringView) -> Int32 raise UsageError {
  let bad = UsageError("bad --\{flag} \{s}: a number from 0")
  guard s.length() > 0 &&
    s.length() <= 9 &&
    s.iter().all(c => c >= '0' && c <= '9') else {
    raise bad
  }
  @string.parse_int(s, radix=10) catch {
    _ => raise bad
  }
}

///|
/// 10 進の数字だけの 1 以上の数。`0x3` や `+3` を受けないよう、標準ライブラリの基数の推し量りを使わない。
fn parse_count(flag : String, s : StringView) -> Int32 raise UsageError {
  let bad = UsageError("bad --\{flag} \{s}: a number from 1")
  guard s.length() > 0 &&
    s.length() <= 9 &&
    s.iter().all(c => c >= '0' && c <= '9') else {
    raise bad
  }
  let n = @string.parse_int(s, radix=10) catch { _ => raise bad }
  guard n >= 1 else { raise bad }
  n
}

///|
/// コマンドを実行する。read はパスからブックのバイト列を引く関数、now は今の日付と時刻のシリアル値
/// （--today を省いたコマンドと、計算の結果の無い式を埋めるときに使う。TODAY() はその整数部）。
/// --today を渡すと、NOW() はその日の 0 時になる。ファイルの読み書きはしない。
fn execute(
  command : Command,
  read : (String) -> Bytes raise,
  now~ : Double = 0.0,
) -> Output raise {
  let open_book = (path : String) => @xlsx.Book::open(read(path))
  // 値を読むコマンドは、計算の結果を持たない式を計算した値で埋めてから読む。
  let open_filled = (path : String) => {
    let book = @xlsx.Book::open(read(path))
    let filled = fill_uncached(book, now)
    (book, filled)
  }
  let json = (j : Json) => { stdout: j.stringify(), file: None, failed: false, }
  match command {
    Help(name) => { stdout: help_text(name), file: None, failed: false, }
    Sheets(path~) => json(sheets_json(open_book(path)))
    Read(path~, sheet~, range~, with_empty_formulas~) => {
      let (book, filled) = open_filled(path)
      json(read_json(book, filled, sheet, range, with_empty_formulas))
    }
    Find(path~, sheet~, query~) =>
      json(find_json(open_book(path), sheet, query, now))
    Table(path~, sheet~, header~, range~, key~, format=Values) =>
      json(table_json(open_filled(path), sheet, header, range, key))
    Table(path~, sheet~, header~, range~, key~, format=Xwb) =>
      json(xwb_table_json(open_filled(path).0, sheet, header, range, key))
    Cf(path~, sheet~, range~, header_row~, rule~, today=t) =>
      json(
        cf_json(
          open_book(path),
          sheet,
          range,
          header_row,
          rule,
          t.map(d => d.to_double()).unwrap_or(now),
        ),
      )
    CfRules(path~, sheet~) => json(cf_rules_json(open_book(path), sheet))
    Validations(path~, sheet~, today=t) =>
      json(
        validations_json(
          open_book(path),
          sheet,
          t.map(d => d.to_double()).unwrap_or(now),
        ),
      )
    DiffKeyed(a~, b~, sheet~, key~, header~) =>
      json(diff_keyed_json(open_filled(a), open_filled(b), sheet, key, header))
    DiffPositional(a~, b~) =>
      json(diff_positional_json(open_filled(a).0, open_filled(b).0))
    Dump(path~) =>
      {
        stdout: @view.dump(open_filled(path).0.workbook),
        file: None,
        failed: false,
      }
    Check(path~) => {
      let (j, found) = check_json(open_book(path), now)
      { stdout: j.stringify(), file: None, failed: found, }
    }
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
        failed: false,
      }
    }
  }
}

///|
/// 計算の結果を持たない式のセル（ほかの道具で書いたファイルで起きる）と、Excel が揮発性とする関数（TODAY、OFFSET など）を使う式とその下流を、
/// src/calc で計算した値で埋める（Calc::recalc_missing）。ほかの計算の結果を持つセルは、ファイルの値のまま残す
/// （Excel の値を xcel の計算で上書きしない）。埋めたセル（配列数式は範囲のセルも）を、シートの位置とセルで返す。
/// FIXME: now は 1900 年基準のシリアル値。1904 年基準のブックの TODAY() と NOW() は 1462 日ずれる
fn fill_uncached(
  book : @xlsx.Book,
  now : Double,
) -> Map[(Int32, @core.CellRef), Bool] {
  let filled : Map[(Int32, @core.CellRef), Bool] = Map([])
  let wb = book.workbook
  // 計算する式が無ければ、依存のグラフを作らずに返す（多くのブックはこれで済む）
  if !@calc.needs_recalc_on_open(wb) {
    return filled
  }
  for k in recalculated_with_report(book, now).1.changed {
    if wb.sheet_index(k.sheet) is Some(i) &&
      wb.sheet_at(i).bind(s => s.get(k.at)) is Some(c) &&
      !(c.value is Empty) {
      filled.set((i, k.at), true)
    }
  }
  filled
}
