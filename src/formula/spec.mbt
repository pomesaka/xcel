///|
/// 関数の仕様。1 つの関数について、引数の名前、xlsx の接頭辞、揮発性、参照を返すか、3D 参照を受けるか、旧アドインの
/// 関数か、位置だけを読む引数、評価するセルの位置に依るか、行の見え方を読むか、本体を、この仕様 1 件だけが持つ。
/// 各ファイルが自分の関数の仕様の並び（`*_specs`）を持ち、registry が 1 か所でつなぐ。

///|
/// xlsx の式に書くときの、関数の名前の接頭辞。構文木では接頭辞を外して持ち、文字列に戻すときに付け直す。
/// 根拠: [MS-XLSX] 2.2.2 Formulas の future-function-list と、2.2.3 Functions の表
/// （https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/3d025add-118d-4413-9856-ab65712ec1b0 、
/// https://learn.microsoft.com/en-us/openspecs/office_standards/ms-xlsx/5d1b6d44-6fc1-4ecd-8fef-0b27406cc2bf 、
/// 2026-12-06 に読んだ）。文法と表の両方の名前を入れた。
/// ANCHORARRAY（`A1#`）と SINGLE（`@`）は文書の一覧に無いが、`_xlfn.` を付けて書くとほかの道具（Telerik）の文書にある
/// （検索の要約で見ただけ。FIXME: Excel の保存したファイルで確かめる）。
/// TRIMRANGE も文書の一覧に無いが、2024 年に足された関数で、対応しない版の Excel で開いた式が `_xlfn._TRO_TRIMRANGE`
/// に見えるとほかの記事にある（検索の要約で見ただけ）。FIXME: Excel の保存したファイルで、`_xlfn.TRIMRANGE` と書くかを確かめる。
/// NETWORKDAYS.INTL と WORKDAY.INTL は文法では接頭辞の外に並ぶが、前から付けて書いているので残す。
/// FIXME: この 2 つを Excel が `_xlfn.` を付けて書くかを、Excel の保存したファイルで確かめる。
/// FIXME: 実装した関数のうち ARRAYTOTEXT、VALUETOTEXT、REGEXTEST、REGEXEXTRACT、REGEXREPLACE、PERCENTOF、ENCODEURL は、
/// 上の [MS-XLSX] の表（2024-04-16 の版）に無いので付けずに書いている。Excel の保存したファイルで確かめる。
priv enum Prefix {
  /// 付けない
  Plain
  /// `_xlfn.`。新しい版の Excel で足された関数
  Xlfn
  /// `_xlfn._xlws.`。シートの式だけで使える関数（[MS-XLSX] の worksheet-only-function-list）
  Xlws
  /// `__xludf.`。Google スプレッドシートの書き出しが、Excel に無い関数の式を包む DUMMYFUNCTION に付ける
  Xludf
}

///|
/// 関数の値が、参照の先のセルのほかに、計算する時点の状態で変わるか。
/// 根拠: Excel の再計算の文書の「The following Excel functions are volatile」の一覧（NOW、TODAY、RANDBETWEEN、OFFSET、
/// INDIRECT、引数によって INFO、CELL、SUMIF）（https://learn.microsoft.com/en-us/office/client-developer/excel/excel-recalculation 、
/// 2026-12-06 に読んだ）。RAND と RANDARRAY は一覧に無いが Always にした。
/// FIXME: SUMIF が引数によって揮発性になる条件は文書に無く、入れていない。INFO と CELL は引数に依らず入れている
priv enum Volatility {
  Stable
  /// 毎回計算する（Expr::is_volatile）。Excel も揮発性とするので、開いたときにも計算し直す。
  /// INDIRECT は、文字から作る参照の先が式から読めないので入れる。CELL は reference を省くと式のあるセルの情報を
  /// 返すが、Excel に合わせて入れる
  Always
  /// Excel は揮発性とするが、xcel は毎回は計算しない（OFFSET）。参照の先は引数の値だけで決まるので、評価で決まった
  /// 範囲を依存として覚えれば足りる（has_dynamic_refs と Env の dynamic_ref）。Excel と同じく、ブックを開いたときだけ、
  /// 保存された値を捨てて計算し直す（Expr::is_excel_volatile、Calc::recalc_missing）
  ExcelOnly
}

///|
/// Excel が揮発性とするか（Always と ExcelOnly）。開いたときに計算し直す式を選ぶのに使う。
fn Volatility::is_excel_volatile(self : Volatility) -> Bool {
  !(self is Stable)
}

///|
/// xlsx の式に書くときの接頭辞。付けない関数は空。
fn Prefix::to_xlsx(self : Prefix) -> String {
  match self {
    Plain => ""
    Xlfn => "_xlfn."
    Xlws => "_xlfn._xlws."
    Xludf => "__xludf."
  }
}

///|
/// 値を読まず、参照の位置だけを使う引数。依存に覚えない（refs.mbt の each_dependency）。
priv enum PositionArgs {
  NoArgs
  /// 1 番目の引数だけ（OFFSET、INDEX、ISREF）
  First
  /// 全部の引数（ROW、COLUMN、ROWS、COLUMNS、AREAS、SHEETS）
  All
  /// CELL。info_type が直に書いた "contents" でなければ、2 番目の引数（reference）
  CellInfo
}

///|
/// 引数の名前。画面が式を打つときの候補と引数のヒントに使う。
priv enum Params {
  /// Microsoft の文書の Syntax と照らした名前（2026-12 に照らした）。support.microsoft.com の各関数のページの表記どおりにする。
  /// 省ける引数は `[` `]` で囲み、繰り返す引数は最後に `"..."` を置く
  Documented(Array[String])
  /// 文書と照らしていない。画面は名前の候補だけを出す
  Unchecked
}

///|
/// Excel が 1 つの関数に受ける引数の数の上限。根拠は Excel の仕様と制限の表「関数の引数 255」
/// （https://support.microsoft.com/en-us/office/excel-specifications-and-limits-1672b34d-7043-467e-8e27-269d656771c3）。
/// FIXME: 上限が 255 であることは、この頁を読み直して確かめていない（引数が 255 を超える式は構文解析が先に断る）
let max_args : Int32 = 255

///|
/// 文書の名前から決まる引数の数の下限と上限。省けない名前（`[` で始まらず `...` でない）の数から、`...` があれば
/// max_args、無ければ名前の数まで。Unchecked なら None で、数を見ない（本体が見る）。
/// Excel は数の合わない式を打った時点で断るので、Excel が保存したファイルには出ない。ほかの道具が書いた式と CLI で
/// 書いた式のために、本体の前に #VALUE! で断る（check_argc と同じエラー）。
fn Params::arity(self : Params) -> (Int32, Int32)? {
  guard self is Documented(ps) else { return None }
  let min = ps.iter().filter(p => !p.has_prefix("[") && p != "...").count()
  Some((min, if ps.contains("...") { max_args } else { ps.length() }))
}

///|
/// 関数の本体。
priv enum Body {
  Native((Array[Expr], Ctx) -> Val raise Fail)
  /// 実装していないが、xlsx の接頭辞を外して読み、付けて書くために載せる名前。呼べば #NAME?
  Unimplemented
}

///|
priv struct FnSpec {
  name : String
  params : Params
  prefix : Prefix
  volatility : Volatility
  /// 参照を返しうる。単一の値として使うと、範囲は暗黙の交差になり、交わらなければ #VALUE! になる
  returns_ref : Bool
  /// 3D 参照を引数に受ける。ほかの関数に渡した 3D 参照は #VALUE!。
  /// 根拠: 3D 参照の文書の関数の表
  /// （https://support.microsoft.com/en-us/office/create-a-3-d-reference-to-the-same-cell-range-on-multiple-worksheets-40ca91ff-9dcb-4ad1-99d2-787d0bc888b6 、
  /// 2026-12-06 に読んだ）。VAR.S や STDEV.S のような新しい名前の関数は表に無いので受けない。SHEETS も 3D 参照を受ける
  /// （数を返す）が、値を読まないので infotext.mbt で別に見る。
  /// FIXME: 表に無い関数（VAR.S、SUMIF など）に渡したときの #VALUE! は、実機で確かめていない
  accepts_3d : Bool
  /// 旧アドインの関数。Excel 2003 までアドインの Analysis ToolPak にあった関数と、その後に足された ERF.PRECISE、
  /// ERFC.PRECISE、IMCOSH などの複素数の関数。ほかの関数と違う振る舞いが 2 つある。
  /// - 真偽値を数にしない。数の引数（直接の値、セル、配列の要素）に来た真偽値を 1 と 0 にせず #VALUE! にする（to_number）
  /// - 持ち上げない。配列の評価でも、1 つの値として読む引数の範囲は暗黙の交差、配列は左上にする（scalar）
  /// 根拠: Excel が保存した値。公開のテストのブック（formulas の test/test_files/test.xlsx）で、旧アドインの関数に
  /// 真偽値のセルを渡した 40 余りの式がどれも #VALUE! で、ISOWEEKNUM、ROUND、NORM.DIST などほかの関数は 1 と 0 として計算していた
  /// （2026-12-06 に確かめた）。同じブックの配列数式で、範囲を渡した 60 余りの式（ERF、EDATE、COMPLEX、IMCOSH、MROUND、
  /// CUMIPMT など）が暗黙の交差の値（式のセルが範囲と交わらないので #VALUE!）で、LEN、ROUND、VALUE などほかの関数は
  /// 要素ごとに計算していた（2026-12-06 に確かめた）。文書には書かれていない。
  /// FIXME: テストのブックに真偽値を渡した式が無い関数（ACCRINT、COUPPCD、ODDFYIELD、PRICEMAT、QUOTIENT、
  /// SERIESSUM、WORKDAY、YIELDMAT、IMCOSH などの 2013 年に足された複素数の関数）は、真偽値の扱いを実機で確かめていない
  toolpak : Bool
  position_args : PositionArgs
  /// 評価するセルの位置か、評価のたびに違う値を読む（ROW、COLUMN、CELL、乱数）。式をずらしたときの控え（shift_memo.mbt）に使う
  varies_by_cell : Bool
  /// 行の見え方（Env の row_visibility）を読む（SUBTOTAL、AGGREGATE）。行を隠すか見せたときに計算し直す式を選ぶのに使う
  reads_row_visibility : Bool
  body : Body
}

///|
/// 仕様を作る。名前の付いた引数を省くと、その属性を持たない。
fn spec(
  name : String,
  params : Params,
  body : Body,
  prefix~ : Prefix = Plain,
  volatility~ : Volatility = Stable,
  returns_ref~ : Bool = false,
  accepts_3d~ : Bool = false,
  toolpak~ : Bool = false,
  position_args~ : PositionArgs = NoArgs,
  varies_by_cell~ : Bool = false,
  reads_row_visibility~ : Bool = false,
) -> FnSpec {
  {
    name,
    params,
    prefix,
    volatility,
    returns_ref,
    accepts_3d,
    toolpak,
    position_args,
    varies_by_cell,
    reads_row_visibility,
    body,
  }
}

///|
/// 名前で振る本体を、1 つの名前に決めた本体にする。
fn by_name(
  name : String,
  f : (String, Array[Expr], Ctx) -> Val raise Fail,
) -> Body {
  Native((args, ctx) => f(name, args, ctx))
}

///|
/// 実装していないが、xlsx の接頭辞のために載せる名前。
/// 根拠は Prefix と同じ [MS-XLSX] の表
fn unimplemented_specs() -> Array[FnSpec] {
  [
    ..[
      "COPILOT", "FIELDVALUE", "FILTERXML", "FORECAST.ETS", "FORECAST.ETS.CONFINT",
      "FORECAST.ETS.SEASONALITY", "FORECAST.ETS.STAT", "LONGTEXT", "PQSOURCE", "PYTHON_STR",
      "PYTHON_TYPE", "PYTHON_TYPENAME", "QUERYSTRING", "SINGLE", "WEBSERVICE",
    ].map(n => spec(n, Unchecked, Unimplemented, prefix=Xlfn)),
    spec("PY", Unchecked, Unimplemented, prefix=Xlws),
  ]
}

///|
/// 全部の関数の仕様の控え。初めて引いたときに作る（registry）。
/// WHY 関数にして遅らせる: 仕様の本体が関数の呼び出し（call）を通して registry を引くので、トップレベルの let に
/// すると定義が輪になる。*_specs() は本体のクロージャを作るだけにし、作る途中で registry を引かない
/// （引くと、控えがまだ無いので作り直しを繰り返し、エラーにならずにスタックがあふれる）
let registry_cache : Ref[Map[String, FnSpec]?] = Ref(None)

///|
/// 全部の関数の仕様。名前は大文字。同じ名前が 2 度あれば、作るときに止まる。
fn registry() -> Map[String, FnSpec] {
  if registry_cache.val is Some(m) {
    return m
  }
  let m : Map[String, FnSpec] = Map([])
  for
    specs in [
      core_specs(),
      aggregate_specs(),
      amort_specs(),
      bessel_specs(),
      bonds_specs(),
      complex_specs(),
      database_specs(),
      distrib_specs(),
      engineering_specs(),
      finance_specs(),
      hypothesis_specs(),
      info_specs(),
      math_specs(),
      matrix_specs(),
      numerals_specs(),
      oddbonds_specs(),
      probability_specs(),
      refinfo_specs(),
      regress_specs(),
      stats_specs(),
      text_specs(),
      bytes_specs(),
      unimplemented_specs(),
    ] {
    for s in specs {
      if m.contains(s.name) {
        abort("関数の仕様が 2 つある: \{s.name}")
      }
      m.set(s.name, s)
    }
  }
  registry_cache.val = Some(m)
  m
}

///|
/// 実装した関数の仕様。実装していない名前と、接頭辞のためだけに載せた名前は None。
fn implemented_spec(name : String) -> FnSpec? {
  match registry().get(name) {
    Some({ body: Native(_), .. } as s) => Some(s)
    _ => None
  }
}

///|
/// 実装した関数の名前（大文字）。画面が式を打つときの候補に使う。
pub fn implemented_function_names() -> Array[String] {
  registry()
  .values()
  .filter(s => s.body is Native(_))
  .map(s => s.name)
  .collect()
}

///|
/// 関数の引数名の並びを返す。名前は大文字で引く。文書と照らした名前が無ければ None。
/// 返す配列は写しで、書き換えても仕様は変わらない。
pub fn function_args(name : String) -> Array[String]? {
  match implemented_spec(name) {
    Some({ params: Documented(ps), .. }) => Some(ps.copy())
    _ => None
  }
}
