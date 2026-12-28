///|
/// 引数を解釈したコマンド。行の番号は Excel の 1 から数える綴りを、ここで 0 からの番号に直して持つ。
#derive(Eq, Debug)
enum Command {
  /// 読むコマンド（sheets、read、table、cf、validations、find、check）。そのブックを開いた xcel-serve があれば
  /// サーバーの今の値で、無ければファイルで答える（main の run_read）。today は `--today`（cf と validations だけ）
  Query(path~ : String, query~ : @view.ReadQuery, today~ : Int32?)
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
  /// `xcel rules`。check の規則の登録の一覧。ブックを読まない
  Rules(profile~ : @view.Profile?, markdown~ : Bool)
  /// `xcel new`。sheets の名前の順のシートを持つ空のブックを、まだ無いファイル path に作る（空なら Sheet1 だけ）
  New(path~ : String, sheets~ : Array[String])
  /// `xcel drawing`。答えは読むコマンドの Drawing と同じ道で作り（Command::query）、out があれば、答えの画像の部品を
  /// そのフォルダに書き出す（main の extract_media）
  Drawing(path~ : String, sheet~ : String?, graph~ : Bool, out~ : String?)
}

///|
/// 読むコマンドの問い。drawing は、画像の書き出しを除けば読むコマンドと同じ。
fn Command::query(self : Command) -> (String, @view.ReadQuery, Int32?)? {
  match self {
    Query(path~, query~, today~) => Some((path, query, today))
    Drawing(path~, sheet~, graph~, ..) =>
      Some((path, Drawing(sheet~, graph~), None))
    _ => None
  }
}

///|
/// コマンドが読むブックのパス。
fn Command::inputs(self : Command) -> Array[String] {
  match self {
    Query(path~, ..) | Dump(path~) | Drawing(path~, ..) => [path]
    DiffKeyed(a~, b~, ..) | DiffPositional(a~, b~) => [a, b]
    Resave(input~, ..) => [input]
    Rules(..) | New(..) => []
  }
}

///|
/// 呼ぶ側が手元の今日の日付を渡す要があるか。式を評価するコマンド（cf、validations）で --today を省いたときと、
/// 値を読むコマンドが計算の結果の無い式を計算して埋めるときに使う。
fn Command::needs_today(self : Command) -> Bool {
  match self {
    Resave(..) | Rules(..) | New(..) | Drawing(..) => false
    Query(query~, today~, ..) => today is None && query.reads_values()
    DiffKeyed(..) | DiffPositional(..) | Dump(..) => true
  }
}

///|
/// 実行の結果。標準出力に出す文字と、書き出すファイル。
struct Output {
  stdout : String
  file : FileOut?
  /// 終了コードを 1 にするか。出力は標準出力に出す（xcel check が壊れたものを見つけたとき）
  failed : Bool
}

///|
/// 書き出すファイルと、その書き方。
priv enum FileOut {
  /// あれば置き換える（resave）
  Replace(String, Bytes)
  /// まだ無いときだけ作る。あれば断る（new）。無いことを確かめてから書く 2 段にせず、作る 1 回で決める
  /// （間に作られたファイルを上書きしないため）
  CreateNew(String, Bytes)
}

///|
/// 誤りのある使い方。終了コード 1 と、標準エラーの `{"error": …}` にする。
suberror UsageError {
  UsageError(String)
}

///|
/// 標準エラーに出す 1 行。
fn error_json(e : Error) -> String {
  @view.ErrorReply::{ error: error_message(e), }.to_json().stringify()
}

///|
/// 誤りの文。UsageError なら書いた文のまま、ほかは表示の形。
fn error_message(e : Error) -> String {
  match e {
    UsageError(m) => m
    other => "\{other}"
  }
}

///|
/// コマンドをどこで動かすか。
priv enum Kind {
  /// 手元のファイルを読む（読むコマンドは、そのブックを開いた xcel-serve があればそちらに聞く）。parse_local
  OnFiles
  /// 動いている xcel-serve を通す。parse_remote
  ThroughServer
  /// ブックに依らないチャネル。parse_channel
  ChannelOnly
  /// 動いている xcel-serve と headless の Chrome で撮る。parse_shot
  Capture
}

///|
/// コマンドの表の 1 行。
priv struct CommandSpec {
  name : String
  /// 使い方の 1 行（--help と、引数の誤りの文）
  usage : String
  /// 1 行の説明（xcel --help）
  summary : String
  kind : Kind
}

///|
/// コマンドの一覧。--help、引数の誤りの文、parse_cli がどの解釈に渡すかが、どれもこの表から決まる。
let commands : Array[CommandSpec] = [
  {
    name: "sheets",
    usage: "xcel sheets <book>",
    summary: "シートの一覧（名前、使っている範囲、種類、見え方、固定）",
    kind: OnFiles,
  },
  {
    name: "read",
    usage: "xcel read <book> [--sheet S] [--range A1:Z99] [--with-empty-formulas] [--with-format]",
    summary: "セルの値、表示の文字、式、結合、隠れた行と列、オートフィルター。--with-format でセルの書式（揃え、折り返し、罫線、塗り、文字の色）も",
    kind: OnFiles,
  },
  {
    name: "find",
    usage: "xcel find <book> <文字> [--sheet S] [--formulas] [--case] [--whole]",
    summary: "文字を含むセル（既定は表示の文字、--formulas は式と入れた値）。--case は大文字小文字を区別し、--whole はセル全体の一致",
    kind: OnFiles,
  },
  {
    name: "table",
    usage: "xcel table <book> [--sheet S] [--header-rows N|N:M] [--range A1:Z99] [--key 見出し] [--as xwb]",
    summary: "見出し付きの表として読む",
    kind: OnFiles,
  },
  {
    name: "cf",
    usage: "xcel cf <book> [--sheet S] [--range A1:Z99] [--header-row N] [--rule P] [--today yyyy-mm-dd] | xcel cf <book> --rules [--sheet S]",
    summary: "条件付き書式の塗り（ガントの棒と、全行に同じく出る帯）。--rules は規則そのもの",
    kind: OnFiles,
  },
  {
    name: "validations",
    usage: "xcel validations <book> [--sheet S] [--today yyyy-mm-dd]",
    summary: "入力規則と選択肢",
    kind: OnFiles,
  },
  {
    name: "drawing",
    usage: "xcel drawing <book> [--sheet S] [--as graph] [--out <dir>]",
    summary: "図（図形、つなぎ線、画像、グループ、グラフ）を構造として読む。--out は画像をフォルダに書き出す",
    kind: OnFiles,
  },
  {
    name: "diff",
    usage: "xcel diff <a> <b> [--key 見出し [--sheet S] [--header-rows N|N:M]]",
    summary: "2 つの版の差分。--key でキーの欄の値で行を対応させる",
    kind: OnFiles,
  },
  {
    name: "dump",
    usage: "xcel dump <book>",
    summary: "ブック全体を 1 セル 1 行のテキストにする",
    kind: OnFiles,
  },
  {
    name: "check",
    usage: "xcel check <book> [--profile report|data|default] [--rule a,b] [--no-rule c,d] [--limit N] [--max-col-chars N] [--max-lines N] [--height-slack N]",
    summary: "直さないと壊れたままのもの（循環参照、指す先の無い構造化参照）と、規則で選んだ提案",
    kind: OnFiles,
  },
  {
    name: "rules",
    usage: "xcel rules [--profile report|data|default] [--markdown]",
    summary: "check の提案の規則の一覧（名前、単位、直せるか、既定に入る表の型）",
    kind: OnFiles,
  },
  {
    name: "resave",
    usage: "xcel resave <in> <out>",
    summary: "読んで何も変えずに書く（往復の確かめ）",
    kind: OnFiles,
  },
  {
    name: "new",
    usage: "xcel new <book.xlsx> [--sheet 名前 [--sheet 名前 ...]]",
    summary: "空のブックを作る。シートは --sheet の名前の順で、省くと Sheet1 だけ。ファイルが既にあるか、フォルダが無ければ断る。サーバーを通さない（まだ開いたサーバーが無いため）",
    kind: OnFiles,
  },
  {
    name: "set",
    usage: "xcel set <book> [--sheet S] <A1> <値|=式> | xcel set <book> [--sheet S] --cells '{\"A1\": \"値\", \"B2\": \"=式\"}' | xcel set <book> [--sheet S] --cells - （JSON を標準入力から） | xcel set <book> [--sheet S] --key 見出し=値 --column 見出し [--header-rows N|N:M] <値|=式>",
    summary: "動いている xcel-serve を通して 1 つのセルに書く（'12 は文字の 12）。--cells は番地と値の JSON で複数のセルを 1 回で書く。--key は、キーの欄がその値の行の、--column の欄に書く",
    kind: ThroughServer,
  },
  {
    name: "format",
    usage: "xcel format <book> [--sheet S] <A1:B2> [--num-fmt 書式] [--bold|--no-bold] [--fill #RRGGBB|none] [--color #RRGGBB|none] [--underline|--no-underline] [--align general|left|center|right] [--valign top|center|bottom] [--wrap|--no-wrap] [--border bottom|top|left|right|outside|all|none [--line thin|medium] [--border-color #RRGGBB|none]]",
    summary: "動いている xcel-serve を通して、範囲のセルの書式（表示の形式、太字、塗り、文字の色、下線、横と縦の揃え、折り返し、罫線）を変える。渡した項目だけ変える",
    kind: ThroughServer,
  },
  {
    name: "fix",
    usage: "xcel fix <book> [--sheet S] --rule a[,b] [--range A1:H20] [--max-col-chars N] [--height-slack N] [--dry-run]",
    summary: "動いている xcel-serve を通して、check の名指した規則の当たるセルを直す（直せる規則だけ。値と書式を 1 つの版で）。--dry-run は直す中身だけを返す",
    kind: ThroughServer,
  },
  {
    name: "replace",
    usage: "xcel replace <book> [--sheet S] <範囲> <探す語> <置き換える語> [--dry-run]",
    summary: "動いている xcel-serve を通して、範囲の文字の値のセルの中の語を置き換える（そのままの一致で、大文字と小文字、全角と半角を区別する。式と数のセルは置き換えず skipped に入れる）。1 回の書き込みで版は 1 つ。--dry-run は置き換える中身だけを返す",
    kind: ThroughServer,
  },
  {
    name: "row-height",
    usage: "xcel row-height <book> [--sheet S] <行>[:<行>] <高さ|default|fit>",
    summary: "動いている xcel-serve を通して、行の高さ（ポイント、409 まで）を変える。default でシートの既定の高さに戻し、fit で中身に合わせる",
    kind: ThroughServer,
  },
  {
    name: "col-width",
    usage: "xcel col-width <book> [--sheet S] <列>[:<列>] <幅|default|fit>",
    summary: "動いている xcel-serve を通して、列の幅（文字の幅、255 まで）を変える。default でシートの既定の幅に戻し、fit で中身に合わせる",
    kind: ThroughServer,
  },
  {
    name: "hide-rows",
    usage: "xcel hide-rows <book> [--sheet S] <行>[:<行>]",
    summary: "動いている xcel-serve を通して、行を隠す。SUBTOTAL と AGGREGATE を計算し直す",
    kind: ThroughServer,
  },
  {
    name: "show-rows",
    usage: "xcel show-rows <book> [--sheet S] <行>[:<行>]",
    summary: "動いている xcel-serve を通して、隠れた行を見せる。SUBTOTAL と AGGREGATE を計算し直す",
    kind: ThroughServer,
  },
  {
    name: "hide-cols",
    usage: "xcel hide-cols <book> [--sheet S] <列>[:<列>]",
    summary: "動いている xcel-serve を通して、列を隠す。式の値は変わらない",
    kind: ThroughServer,
  },
  {
    name: "show-cols",
    usage: "xcel show-cols <book> [--sheet S] <列>[:<列>]",
    summary: "動いている xcel-serve を通して、隠れた列を見せる。式の値は変わらない",
    kind: ThroughServer,
  },
  {
    name: "filter",
    usage: "xcel filter <book> [--sheet S] '<JSON>' | --clear",
    summary: "動いている xcel-serve を通して、オートフィルターを置いて条件を当て、行の隠れを作り直す。--clear で外して行を見せる",
    kind: ThroughServer,
  },
  {
    name: "freeze",
    usage: "xcel freeze <book> [--sheet S] <行の数> [<列の数>] | --clear",
    summary: "動いている xcel-serve を通して、上から行の数と左から列の数を固定する（列を省けば 0）。--clear で外す",
    kind: ThroughServer,
  },
  {
    name: "add-sheet",
    usage: "xcel add-sheet <book> <名前>",
    summary: "動いている xcel-serve を通して、空のシートを末尾に足す",
    kind: ThroughServer,
  },
  {
    name: "rename-sheet",
    usage: "xcel rename-sheet <book> <シート> <新しい名前>",
    summary: "動いている xcel-serve を通して、シートの名前を変える。ブック中の式と名前の定義のシートの名前も書き換える",
    kind: ThroughServer,
  },
  {
    name: "delete-sheet",
    usage: "xcel delete-sheet <book> <シート>",
    summary: "動いている xcel-serve を通して、シートを消す。ほかの式でこのシートを指す参照は #REF! になる",
    kind: ThroughServer,
  },
  {
    name: "move-sheet",
    usage: "xcel move-sheet <book> <シート> <位置>",
    summary: "動いている xcel-serve を通して、シートを並びの位置（1 から数えた、xcel sheets の並びの番号。隠したシートも数える）へ移す",
    kind: ThroughServer,
  },
  {
    name: "merge",
    usage: "xcel merge <book> [--sheet S] <範囲>",
    summary: "動いている xcel-serve を通して、範囲を結合する。左上のほかのセルに値か式があれば断る",
    kind: ThroughServer,
  },
  {
    name: "unmerge",
    usage: "xcel unmerge <book> [--sheet S] <範囲>",
    summary: "動いている xcel-serve を通して、範囲に掛かる結合を全部外す",
    kind: ThroughServer,
  },
  {
    name: "set-validation",
    usage: "xcel set-validation <book> [--sheet S] [--index N] '<規則の JSON>'",
    summary: "動いている xcel-serve を通して、入力規則を足す（--index で置き換える）。JSON は xcel validations の規則 1 つと同じ形",
    kind: ThroughServer,
  },
  {
    name: "delete-validation",
    usage: "xcel delete-validation <book> [--sheet S] --index N",
    summary: "動いている xcel-serve を通して、入力規則を消す",
    kind: ThroughServer,
  },
  {
    name: "set-cf",
    usage: "xcel set-cf <book> [--sheet S] [--priority P] '<規則の JSON>'",
    summary: "動いている xcel-serve を通して、条件付き書式の規則を足す（--priority で置き換える）。JSON は xcel cf --rules の規則 1 つと同じ形",
    kind: ThroughServer,
  },
  {
    name: "delete-cf",
    usage: "xcel delete-cf <book> [--sheet S] --priority P",
    summary: "動いている xcel-serve を通して、条件付き書式の規則を消す",
    kind: ThroughServer,
  },
  {
    name: "insert-rows",
    usage: "xcel insert-rows <book> [--sheet S] <行> [<行の数>]",
    summary: "動いている xcel-serve を通して、<行> の前に行を足す。式の参照、結合、条件付き書式などもずらす",
    kind: ThroughServer,
  },
  {
    name: "delete-rows",
    usage: "xcel delete-rows <book> [--sheet S] [--drop-comments] <行> [<行の数>]",
    summary: "動いている xcel-serve を通して、<行> から行を消す。消えたセルを指す参照は #REF! になる。範囲が全部消える未解決のコメントがあれば断る（--drop-comments で一緒に消す）",
    kind: ThroughServer,
  },
  {
    name: "insert-cols",
    usage: "xcel insert-cols <book> [--sheet S] <列> [<列の数>]",
    summary: "動いている xcel-serve を通して、<列>（C のような列の文字）の前に列を足す。式の参照、結合、条件付き書式などもずらす",
    kind: ThroughServer,
  },
  {
    name: "delete-cols",
    usage: "xcel delete-cols <book> [--sheet S] [--drop-comments] <列> [<列の数>]",
    summary: "動いている xcel-serve を通して、<列> から列を消す。消えたセルを指す参照は #REF! になる。範囲が全部消える未解決のコメントがあれば断る（--drop-comments で一緒に消す）",
    kind: ThroughServer,
  },
  {
    name: "insert-cells",
    usage: "xcel insert-cells <book> [--sheet S] <範囲> --shift down|right",
    summary: "動いている xcel-serve を通して、<範囲> にセルを足し、元のセルを下か右へずらす（Excel のセルの挿入）。ずれるのは範囲の列（右なら行）の帯の中だけ",
    kind: ThroughServer,
  },
  {
    name: "delete-cells",
    usage: "xcel delete-cells <book> [--sheet S] [--drop-comments] <範囲> --shift up|left",
    summary: "動いている xcel-serve を通して、<範囲> のセルを消し、下か右のセルを詰める（Excel のセルの削除）。消えたセルを指す参照は #REF! になる。範囲が全部消える未解決のコメントがあれば断る（--drop-comments で一緒に消す）",
    kind: ThroughServer,
  },
  {
    name: "move",
    usage: "xcel move <book> [--sheet S] [--to-sheet T] <範囲> <先の左上>",
    summary: "動いている xcel-serve を通して、範囲を動かす（Excel の切り取りと貼り付け）。動いたセルを指す式は動いた先を指し、上書きしたセルを指す参照は #REF! になる",
    kind: ThroughServer,
  },
  {
    name: "sort",
    usage: "xcel sort <book> [--sheet S] <範囲> --key <列>[:desc][,<列>[:desc]...] [--header] [--case-sensitive]",
    summary: "動いている xcel-serve を通して、範囲の行を列の鍵で並べ替える（Excel のデータの並べ替え）。--header で 1 行目を並べない。隠れた行は動かさない。動いた式の相対の参照は行と一緒にずれ、範囲の外の式は変えない",
    kind: ThroughServer,
  },
  {
    name: "changes",
    usage: "xcel changes <book> [--clear]",
    summary: "人が画面で変えたセルと、人が消した行、列、セルの一覧。--clear で返してから記録を消す",
    kind: ThroughServer,
  },
  {
    name: "save",
    usage: "xcel save <book>",
    summary: "動いている xcel-serve の変更をファイルに書く",
    kind: ThroughServer,
  },
  {
    name: "rename-book",
    usage: "xcel rename-book <book> <新しいファイル名>",
    summary: "動いている xcel-serve が開いているブックの名前を、同じフォルダの中で変える。xlsx とコメントのファイルを一緒に動かし、保存していない変更は持ったまま。文書の中の参照は直さない",
    kind: ThroughServer,
  },
  {
    name: "comments",
    usage: "xcel comments <book>",
    summary: "人がセルや範囲に付けたコメントの一覧（動いている xcel-serve を通す）",
    kind: ThroughServer,
  },
  {
    name: "reply",
    usage: "xcel reply <book> <コメントの id> <本文> [--changed <範囲>[,<範囲>…]]",
    summary: "コメントに返事を書く。返事の前に変えたセルがあれば --changed に範囲を渡す（D6:D8 か シート!D6:D8。シートを省けばコメントのシート）。画面は返事の下に、押すとその範囲へ移る片を出す（xcel-serve を通す）",
    kind: ThroughServer,
  },
  {
    name: "resolve",
    usage: "xcel resolve <book> <コメントの id> [--reopen]",
    summary: "コメントを解決済みにする。--reopen で戻す（xcel-serve を通す）",
    kind: ThroughServer,
  },
  {
    name: "shot",
    usage: "xcel shot <book> [--sheet S] [--range A1:I30] [--scale 1-4] --out <out.png>",
    summary: "動いている xcel-serve の画面と同じ描き方で、シートの範囲の格子を PNG にする（headless の Chrome を使う。XCEL_CHROME で実行ファイルを指定できる）。範囲を省くとシートの描く範囲、--scale の既定は 2",
    kind: Capture,
  },
  {
    name: "channels",
    usage: "xcel channels",
    summary: "xcel-serve につながっている Claude Code のチャネル",
    kind: ChannelOnly,
  },
  {
    name: "channel",
    usage: "xcel channel [--root フォルダ]",
    summary: "Claude Code のチャネルとして動く（.mcp.json から起動される）",
    kind: ChannelOnly,
  },
]

///|
/// コマンドの使い方の 1 行。
fn usage_of(name : String) -> String {
  match spec_of(name) {
    Some(c) => "usage: " + c.usage
    None => usage_line()
  }
}

///|
/// 名前でコマンドの表を引く。
fn spec_of(name : String) -> CommandSpec? {
  commands.search_by(c => c.name == name).map(i => commands[i])
}

///|
/// コマンドの名前を並べた使い方の 1 行（知らないコマンドの誤りの文）。
fn usage_line() -> String {
  "usage: xcel <" + commands.map(c => c.name).join("|") + "> …  (xcel --help)"
}

///|
/// --help の文。
fn help_text(topic : HelpTopic) -> String {
  let lines = []
  match topic {
    Of(name) if spec_of(name) is Some(c) => {
      lines.push(c.usage)
      lines.push("  " + c.summary)
    }
    _ => {
      lines.push(
        "xcel: Excel 互換の表計算の CLI。出力は JSON（dump はテキスト）。詳しくは docs/agent-guide.md",
      )
      for c in commands {
        lines.push("  " + c.usage)
        lines.push("      " + c.summary)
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
  /// くり返せるフラグ（parse_flags の repeatable）の値。渡した順
  lists : Map[String, Array[String]]
}

///|
fn Flags::all(self : Flags, name : String) -> Array[String] {
  self.lists.get(name).unwrap_or([])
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
/// --help で何の使い方を出すか。
// derive はテストの比較だけが使う
#warnings("-unused_value")
#derive(Eq, Debug)
priv enum HelpTopic {
  /// コマンドの一覧（`xcel --help`）
  All
  /// 1 つのコマンドの使い方（`xcel help <コマンド>`、`xcel <コマンド> … --help`）
  Of(String)
}

///|
/// 引数を解釈した、CLI の 1 回の実行。
priv enum Cli {
  /// `--help`
  Help(HelpTopic)
  Local(Command)
  Remote(RemoteParse)
  Channel(ChannelCommand)
  Shot(ShotCommand)
}

///|
/// 引数を解釈する。使い方を求める引数（help_of）を先に見て、ほかはコマンドの表の種類（Kind）の解釈に渡す。
fn parse_cli(args : Array[String]) -> Cli raise UsageError {
  if help_of(args) is Some(topic) {
    return Help(topic)
  }
  guard args is [name, .. rest] && spec_of(name) is Some(spec) else {
    raise UsageError(usage_line())
  }
  let rest = rest.to_owned()
  match spec.kind {
    OnFiles => Local(parse_local(name, rest))
    ThroughServer => Remote(parse_remote(name, rest))
    ChannelOnly => Channel(parse_channel(name, rest))
    Capture => Shot(parse_shot(rest))
  }
}

///|
/// `--` より前の引数。`--` の後ろは位置引数で、フラグとも --help とも読まない（parse_flags と help_of が使う）。
fn before_separator(args : ArrayView[String]) -> ArrayView[String] {
  match args.search("--") {
    Some(i) => args[:i]
    None => args
  }
}

///|
/// 使い方を求める引数なら、何の使い方か。`xcel --help`（-h、help）は一覧、`xcel help <コマンド>` と
/// `xcel <コマンド> … --help` はそのコマンドの使い方。どのコマンドでも、ほかの引数に依らず使い方を返す。
fn help_of(args : Array[String]) -> HelpTopic? {
  let known = (name : String) => {
    commands.search_by(c => c.name == name) is Some(_)
  }
  match args {
    ["--help" | "-h" | "help"] => Some(All)
    ["help" | "--help" | "-h", name] if known(name) => Some(Of(name))
    [name, .. rest] if known(name) && before_separator(rest).contains("--help") =>
      Some(Of(name))
    _ => None
  }
}

///|
/// 手元のファイルを読むコマンド（Kind が OnFiles）の引数を解釈する。余った引数、知らないフラグ、値の無いフラグ、
/// 同じフラグの重複、矛盾する指定は断る。
fn parse_local(name : String, rest : Array[String]) -> Command raise UsageError {
  let bad = () => UsageError(usage_of(name))
  match name {
    "sheets" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [path] else { raise bad() }
      Query(path~, query=Sheets, today=None)
    }
    "read" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "range"], switches=[
        "with-empty-formulas", "with-format",
      ])
      guard pos is [path] else { raise bad() }
      Query(
        path~,
        query=Read(
          sheet=flags.get("sheet"),
          range=parse_range(flags.get("range")),
          with_empty_formulas=flags.has("with-empty-formulas"),
          with_format=flags.has("with-format"),
        ),
        today=None,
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
        Ok(query) =>
          Query(path~, query=Find(sheet=flags.get("sheet"), query~), today=None)
        Err(e) => raise UsageError(e)
      }
    }
    "table" => {
      let (pos, flags) = parse_flags(rest, [
        "sheet", "header-rows", "range", "key", "as",
      ])
      guard pos is [path] else { raise bad() }
      let xwb = match flags.get("as") {
        None => false
        Some("xwb") => true
        Some(other) => raise UsageError("bad --as \{other}: only xwb")
      }
      Query(
        path~,
        query=Table(
          sheet=flags.get("sheet"),
          header=parse_header_rows(flags.get("header-rows")),
          range=parse_range(flags.get("range")),
          key=flags.get("key"),
          xwb~,
        ),
        today=None,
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
        return Query(path~, query=CfRules(sheet=flags.get("sheet")), today=None)
      }
      Query(
        path~,
        query=Cf(
          sheet=flags.get("sheet"),
          range=parse_range(flags.get("range")),
          header_row=flags
            .get("header-row")
            .map(s => parse_row("header-row", s)),
          rule=flags.get("rule").map(s => parse_count("rule", s)),
        ),
        today=flags.get("today").map(parse_today),
      )
    }
    "drawing" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "out", "as"])
      guard pos is [path] else { raise bad() }
      let graph = match flags.get("as") {
        None => false
        Some("graph") => true
        Some(other) => raise UsageError("bad --as \{other}: only graph")
      }
      Drawing(path~, sheet=flags.get("sheet"), graph~, out=flags.get("out"))
    }
    "validations" => {
      let (pos, flags) = parse_flags(rest, ["sheet", "today"])
      guard pos is [path] else { raise bad() }
      Query(
        path~,
        query=Validations(sheet=flags.get("sheet")),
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
      let (pos, flags) = parse_flags(rest, [
        "profile", "rule", "no-rule", "limit", "max-col-chars", "max-lines", "height-slack",
      ])
      guard pos is [path] else { raise bad() }
      let d = @view.CheckOptions::default()
      let options : @view.CheckOptions = {
        profile: flags.get("profile").map(parse_profile).unwrap_or(d.profile),
        rules: parse_rules(flags.get("rule")),
        no_rules: parse_rules(flags.get("no-rule")),
        limit: flags
        .get("limit")
        .map(s => parse_count("limit", s))
        .unwrap_or(d.limit),
        limits: layout_limits(flags),
      }
      Query(path~, query=Check(options~), today=None)
    }
    "rules" => {
      let (pos, flags) = parse_flags(rest, ["profile"], switches=["markdown"])
      guard pos is [] else { raise bad() }
      Rules(
        profile=flags.get("profile").map(parse_profile),
        markdown=flags.has("markdown"),
      )
    }
    "resave" => {
      let (pos, _) = parse_flags(rest, [])
      guard pos is [input, output] else { raise bad() }
      Resave(input~, output~)
    }
    "new" => {
      let (pos, flags) = parse_flags(rest, [], repeatable=["sheet"])
      guard pos is [path] else { raise bad() }
      // .xlsm や .xltx で作ると、拡張子と中身（マクロの無いブック）が食い違う。`.xlsx` だけの名前は隠しファイルになる
      let file = match path.rev_find("/") {
        Some(i) => path.clamped_view(start=i + 1)
        None => path.clamped_view()
      }
      guard file.length() > 5 && path.to_lower().has_suffix(".xlsx") else {
        raise UsageError(
          "作るブックの拡張子は .xlsx にする: \{path}\n" +
          usage_of(name),
        )
      }
      New(path~, sheets=flags.all("sheet"))
    }
    // 届かない。表の OnFiles の名前は、どれも上で読む（テストの「表のどのコマンドも…」が止める）
    _ =>
      abort("表の OnFiles の名前を parse_local が読まない: " + name)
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
  repeatable~ : Array[String] = [],
) -> (Array[String], Flags) raise UsageError {
  let pos = []
  let values : Map[String, String] = Map([])
  let lists : Map[String, Array[String]] = Map([])
  let on = []
  // `--` の後ろは、`--` で始まっても位置引数（reply の本文など）。前だけをフラグとして読む
  let flags_part = before_separator(args)
  let after = args[flags_part.length():]
  let args = flags_part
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
    guard known.contains(name) || repeatable.contains(name) else {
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
    if repeatable.contains(name) {
      match lists.get(name) {
        Some(l) => l.push(value)
        None => lists[name] = [value]
      }
      continue
    }
    guard !values.contains(name) else {
      raise UsageError("--\{name} given twice")
    }
    values[name] = value
  }
  // after は `--` から始まる
  for a in after[1:] {
    pos.push(a)
  }
  (pos, { values, switches: on, lists, })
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
/// `--profile` の型。名前は @view.Profile::parse の 1 か所で決める。
fn parse_profile(s : String) -> @view.Profile raise UsageError {
  match @view.Profile::parse(s) {
    Some(p) => p
    None => raise UsageError("bad --profile \{s}: report, data or default")
  }
}

///|
/// `--rule a,b` の規則の名前。知らない名前は、xcel rules を見るよう書いて断る。
fn parse_rules(s : String?) -> Array[@view.CheckRule] raise UsageError {
  guard s is Some(s) else { return [] }
  let names = s
    .split(",")
    .map(n => n.trim().to_owned())
    .filter(n => n != "")
    .collect()
  match @view.parse_rule_names(names) {
    Ok(r) => r
    Err(e) => raise UsageError(e)
  }
}

///|
/// check と fix の段 C の閾値の引数（--max-col-chars、--max-lines、--height-slack）。無い引数は既定の値。
/// --height-slack は 0（ずれを許さない）から受ける。
fn layout_limits(flags : Flags) -> @view.LayoutLimits raise UsageError {
  let d = @view.LayoutLimits::default()
  let slack = match flags.get("height-slack") {
    Some(s) => parse_index("height-slack", s)
    None => d.height_slack_lines
  }
  {
    max_col_chars: flags
    .get("max-col-chars")
    .map(s => parse_count("max-col-chars", s))
    .unwrap_or(d.max_col_chars),
    max_lines: flags
    .get("max-lines")
    .map(s => parse_count("max-lines", s))
    .unwrap_or(d.max_lines),
    height_slack_lines: slack,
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
/// ファイルのブックを開き、表示の形式の地域を locale に合わせる。表示の文字を出すコマンドはこれで開く。
fn open_book(bytes : Bytes, locale : @core.Locale) -> @xlsx.Book raise {
  let book = @xlsx.Book::open(bytes)
  book.workbook.styles.set_locale(locale)
  book
}

///|
/// コマンドを実行する。read はパスからブックのバイト列を引く関数、now は今の日付と時刻のシリアル値
/// （--today を省いたコマンドと、計算の結果の無い式を埋めるときに使う。TODAY() はその整数部）。
/// --today を渡すと、NOW() はその日の 0 時になる。locale は表示の形式の地域（main が環境から決める）。ファイルの読み書きはしない。読むコマンドは、ここではいつもファイルを読む
/// （サーバーに聞くかは main が先に決める）。
fn execute(
  command : Command,
  read : (String) -> Bytes raise,
  now~ : Double = 0.0,
  locale~ : @core.Locale = @core.Locale::en_us(),
) -> Output raise {
  // 値を読むコマンドは、計算の結果を持たない式を計算した値で埋めてから読む。
  let open_filled = (path : String) => {
    let book = open_book(read(path), locale)
    fill_on_open(book.workbook, now) |> ignore
    book
  }
  match command {
    Query(..) | Drawing(..) => {
      // 画像の書き出し（drawing --out）は main がファイルを読み書きしてする
      let (path, query, today) = match command {
        Query(path~, query~, today~) => (path, query, today)
        Drawing(path~, sheet~, graph~, ..) =>
          (path, Drawing(sheet~, graph~), None)
        _ => abort("Query か Drawing")
      }
      let now = today.map(d => d.to_double()).unwrap_or(now)
      let reply = @view.answer(
        query,
        file_source(open_book(read(path), locale), query, now),
      ) catch {
        @view.ReadError(m) => raise UsageError(m)
        e => raise e
      }
      {
        stdout: reply.stringify(),
        file: None,
        failed: @view.read_failed(query, reply),
      }
    }
    DiffKeyed(a~, b~, sheet~, key~, header~) =>
      {
        stdout: diff_keyed_json(
          open_filled(a),
          open_filled(b),
          sheet,
          key,
          header,
        ).stringify(),
        file: None,
        failed: false,
      }
    DiffPositional(a~, b~) =>
      {
        stdout: diff_positional_json(open_filled(a), open_filled(b)).stringify(),
        file: None,
        failed: false,
      }
    Dump(path~) =>
      {
        stdout: @view.dump(open_filled(path).workbook),
        file: None,
        failed: false,
      }
    Rules(profile~, markdown~) =>
      {
        stdout: if markdown {
          @view.rules_markdown()
        } else {
          @view.rules_json(profile).stringify()
        },
        file: None,
        failed: false,
      }
    New(path~, sheets~) => {
      let book = new_book(sheets)
      {
        stdout: Json::object({
          "path": Json::string(path),
          "sheets": Json::array(
            book.workbook.sheets().map(s => Json::string(s.name())),
          ),
        }).stringify(),
        file: Some(CreateNew(path, book.save())),
        failed: false,
      }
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
        file: Some(Replace(output, out)),
        failed: false,
      }
    }
  }
}

///|
/// ファイルから開いたブックで、読む問いに答えるのに要るもの。計算（Calc）は要るときに 1 回だけ作る。
/// 値を読む問いで、計算の結果を持たない式（ほかの道具で書いたファイルで起きる）か、Excel が揮発性とする関数（TODAY、OFFSET など）を
/// 使う式があれば、先に計算して埋める（Calc::recalc_missing。ほかの計算の結果を持つセルは、ファイルの値のまま残す）。
/// 計算する式が無ければ、計算は値を変えないので、評価器が要るときまで作らない（多くのブックはこれで済む）。
/// now は 1900 年基準のシリアル値で、1904 年基準のブックでは TODAY() と NOW() がブックの基準にずらして返す。
fn file_source(
  book : @xlsx.Book,
  query : @view.ReadQuery,
  now : Double,
) -> @view.ReadSource {
  let wb = book.workbook
  let made : Ref[@calc.Calc?] = {
    val: if query.reads_values() {
      fill_on_open(wb, now)
    } else {
      None
    },
  }
  let calc = fn() {
    match made.val {
      Some(c) => c
      None => {
        let c = @calc.Calc::new(wb, today=now.floor().to_int(), now~)
        c.recalc_missing() |> ignore
        made.val = Some(c)
        c
      }
    }
  }
  {
    origin: File,
    book: wb,
    cf_evaluator: name => calc().cf_evaluator(name),
    validation_evaluator: name => calc().validation_evaluator(name),
    is_spilled: (name, at) => calc().is_spilled(name, at),
    circular: () => calc().circular().map(k => (k.sheet, k.at)),
    // 計算を作っていなければ、計算した値は無い
    computed: (name, at) => {
      match made.val {
        Some(c) => c.computed(name, at)
        None => false
      }
    },
    shared_anchor: (index, at) => {
      book.shared_formula(index, at).map(sf => sf.anchor)
    },
    rule_extensions: name => book.rule_extensions(name),
    warnings: book.warnings(),
    // 部品を読めなければ、サーバーと同じく理由を標準エラーに出して link を付けない（値は読める）
    hyperlinks: name => {
      book.hyperlinks(name).map(h => (h.range, h.target)) catch {
        e => {
          eprintln(
            "シート \{name} のハイパーリンクの部品を読めなかったので、link を付けない: \{e}",
          )
          []
        }
      }
    },
    drawing: name => book.drawing(name),
    unplaced_media: () => book.unplaced_media(),
  }
}

///|
/// 計算の結果を持たない式と、Excel が揮発性とする関数を使う式とその下流を計算して、ブックに書く（開いたときと同じ）。
/// そういう式が無ければ計算を作らずに None（計算しても値は変わらない）。
fn fill_on_open(wb : @core.Workbook, now : Double) -> @calc.Calc? {
  guard @calc.needs_recalc_on_open(wb) else { return None }
  let c = @calc.Calc::new(wb, today=now.floor().to_int(), now~)
  c.recalc_missing() |> ignore
  Some(c)
}

///|
/// names の順のシートを持つ空のブック（names が空なら Sheet1 だけ）。空のブック（@xlsx.blank_book）を開き、1 つめの名前は
/// Sheet1 の名前の変更、2 つめからはシートの追加として Calc::apply で当てる。サーバーの add-sheet と rename-sheet と
/// 同じ関数を通るので、名前の決まり（長さ、使えない文字、History、大文字と小文字を区別しない重なり）を書き写さない。
fn new_book(names : Array[String]) -> @xlsx.Book raise UsageError {
  // 雛形は固定の部品なので、開くのは失敗しない
  let book = @xlsx.Book::open(@xlsx.blank_book()) catch {
    e => abort("blank_book: \{e}")
  }
  let calc = @calc.Calc::new(book.workbook, today=0)
  for i, name in names {
    let edit : @core.SheetEdit = if i == 0 {
      Rename(from="Sheet1", to=name)
    } else {
      Add(name~)
    }
    // 同じ綴りへの名前の変更は、サーバーと同じく当てない
    if edit is Rename(from~, to~) && from == to {
      continue
    }
    // 空のブックへの名前の変更と追加が断られるのは、名前の決まりだけ
    match calc.apply(Sheet(edit)) {
      Ok(_) => ()
      Err(Model(m)) if @view.sheet_name_refusal(m) is Some(why) =>
        raise UsageError(why)
      Err(_) =>
        abort(
          "new_book: 名前の決まりのほかの理由でシートの編集が断られた",
        )
    }
  }
  book
}

///|
/// `xcel drawing --out dir` で書き出す画像の（部品の名前, 書く先のパス）。答え reply の図の media と unplaced_media
/// （@view.drawing_reply_media）を、重ねずに出てきた順で並べる。書く先の名前は部品の名前の末尾（xl/media/image1.png は image1.png）。
/// 違う部品の末尾が同じなら、片方を黙って落とさないように断る。
fn media_targets(
  reply : Json,
  dir : String,
) -> Array[(String, String)] raise UsageError {
  let names = match @view.drawing_reply_media(reply) {
    Ok(n) => n
    Err(m) =>
      raise UsageError("図の答えから画像の部品を読めない: \{m}")
  }
  let dir = if dir.has_suffix("/") && dir.length() > 1 {
    dir.unsafe_substring(start=0, end=dir.length() - 1)
  } else {
    dir
  }
  let seen : Map[String, String] = Map([])
  names.map(n => {
    let base = match n.rev_split_once("/") {
      Some((_, b)) => b.to_owned()
      None => n
    }
    if seen.get(base) is Some(other) {
      raise UsageError(
        "画像の部品 \{other} と \{n} は名前の末尾が同じ \{base} なので、同じフォルダに書き出せない",
      )
    }
    seen.set(base, n)
    (n, "\{dir}/\{base}")
  })
}

///|
/// 答え reply に、書き出した画像の `"files": {部品の名前: 書いたパス}` を足す。
fn with_files(reply : Json, files : Array[(String, String)]) -> Json {
  guard reply is Object(o) else { return reply }
  o["files"] = Json::object(
    Map::from_array(files.map(f => (f.0, Json::string(f.1)))),
  )
  Json::object(o)
}

///|
/// `--as graph` をサーバーに聞いた答えが、構成図の形（シートが nodes を持つ）かを確かめる。graph の欄を知らない古い
/// xcel-serve は、断らずに既定の形（objects）で答えるので、その答えを構成図として出さずに断る。
fn check_graph_reply(reply : String) -> Unit raise UsageError {
  let parsed : Json? = Some(@json.parse(reply)) catch { _ => None }
  let ok = match parsed {
    Some(Object(r)) =>
      match r.get("sheets") {
        Some(Array(sheets)) =>
          sheets.all(s => s is Object(s) && s.get("nodes") is Some(Array(_)))
        _ => false
      }
    _ => false
  }
  guard ok else {
    raise UsageError(
      "ブックを開いている xcel-serve が --as graph を知らない古い版で、構成図の形で答えなかった。xcel-serve を起動し直す",
    )
  }
}
