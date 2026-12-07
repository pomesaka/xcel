///|
/// 日付（週の番号、年の割合、360 日の日数、時刻の文字）、文字（文字の番号、置き換え、書式付きの数）、
/// 情報（型とエラーの種類）、検索と参照（行と列の入れ替え、セルの番地の文字）の関数。

///|
/// infotext.mbt の関数の仕様。
fn info_specs() -> Array[FnSpec] {
  [
    // 根拠: ISFORMULA の文書「reference は、セルの参照か、式か、セルを指す名前。参照でなければ #VALUE!」
    // （https://support.microsoft.com/en-us/office/isformula-function-e4d1355f-7121-4ef2-801e-3839bfd6b1e5）。
    // 範囲は左上のセルを見る。FIXME: 範囲の左上を見ること、こぼした値のセルを偽にすることは、実機で確かめていない
    spec(
      "ISFORMULA",
      Documented(["reference"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let (s, r) = ref_arg(args, 0, ctx)
        Scalar(Bool((ctx.env.cell_formula)(s, r.start) is Some(_)))
      }),
      prefix=Xlfn,
    ),
    // 根拠: FORMULATEXT の文書「式の入っていないセルを指せば #N/A」
    // （https://support.microsoft.com/en-us/office/formulatext-function-0a786771-54fd-4ae2-96ee-09cda35439c8）。
    // 範囲は左上のセルを見る。画面の綴り（display_formula）で、先頭に = を付ける。
    // FIXME: 配列数式の { } は付けていない。空白と大文字小文字は、書いたとおりでなく、読んだ式を書き直した綴りになる
    spec(
      "FORMULATEXT",
      Documented(["reference"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let (s, r) = ref_arg(args, 0, ctx)
        match (ctx.env.cell_formula)(s, r.start) {
          Some(e) => Scalar(Text("=" + display_formula(e.to_formula())))
          None => raise Fail(NA)
        }
      }),
      prefix=Xlfn,
    ),
    // 根拠: PHONETIC の文書「reference が範囲なら、左上のセルのふりがな。離れたセルの範囲なら #N/A」
    // （https://support.microsoft.com/en-us/office/phonetic-function-9a329dac-0c0f-42f8-9a55-639086988554）。
    // 読みの無いセルは文字そのもの、文字でない値は空の文字列にする。
    // FIXME: 読みの無いセルと数のセルの結果、範囲の左上だけを見ること（範囲の文字をつなぐという記事もある）は、実機で確かめていない
    // 引数の名前は https://support.microsoft.com/en-us/office/phonetic-function-9a329dac-0c0f-42f8-9a55-639086988554 の Syntax
    spec(
      "PHONETIC",
      Documented(["reference"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match eval(args[0], ctx) {
          Ref(s, r) =>
            match (ctx.env.cell_phonetic)(s, r.start) {
              Some(p) => Scalar(Text(p))
              None =>
                match (ctx.env.get_cell)(s, r.start) {
                  Text(t) => Scalar(Text(t))
                  Error(e) => raise Fail(e)
                  _ => Scalar(Text(""))
                }
            }
          Refs(_, _) | Ref3d(_, _) => raise Fail(NA)
          v => Scalar(Text(to_text(need(scalar(v, ctx)))))
        }
      }),
    ),
    spec("SHEET", Documented(["[value]"]), Native(impl_sheet), prefix=Xlfn),
    // 根拠: SHEETS の文書「reference を省くとブックのシートの数。正しい値でなければ #REF!」
    // （https://support.microsoft.com/en-us/office/sheets-function-770515eb-e1e8-45ce-8066-b557e5e4b80b）。
    // 3D 参照は並びのシートの数（文書の例「Sheet2 と Sheet3 を含む 3D 参照の名前 My3DRef で 2」）。
    spec(
      "SHEETS",
      Documented(["[reference]"]),
      Native((args, ctx) => {
        check_argc(args, 0, 1)
        if absent(args, 0) {
          num((ctx.env.sheet_names)().length().to_double())
        } else {
          match eval(args[0], ctx) {
            Ref(_, _) => num(1.0)
            Ref3d(sheets, _) => num(sheets.length().to_double())
            Scalar(Error(e)) => raise Fail(e)
            _ => raise Fail(Ref)
          }
        }
      }),
      prefix=Xlfn,
      position_args=All,
    ),
    spec(
      "WEEKNUM",
      Documented(["serial_number", "[return_type]"]),
      Native((args, ctx) => fn_weeknum(args, ctx)),
      toolpak=true,
    ),
    spec(
      "ISOWEEKNUM",
      Documented(["date"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        num(iso_week(date_serial_arg(args, 0, ctx)).to_double())
      }),
      prefix=Xlfn,
    ),
    spec(
      "YEARFRAC",
      Documented(["start_date", "end_date", "[basis]"]),
      Native((args, ctx) => fn_yearfrac(args, ctx)),
      toolpak=true,
    ),
    // 根拠: DAYS360 の文書（https://support.microsoft.com/en-us/office/days360-function-b9a509fd-49ef-407e-94df-0cbda5718c2a）
    spec(
      "DAYS360",
      Documented(["start_date", "end_date", "[method]"]),
      Native((args, ctx) => {
        check_argc(args, 2, 3)
        let s = date_of(date_serial_arg(args, 0, ctx))
        let e = date_of(date_serial_arg(args, 1, ctx))
        let euro = !absent(args, 2) && bool_arg(args, 2, ctx)
        num(days360(s, e, euro).to_double())
      }),
    ),
    // 根拠: TIMEVALUE の文書「日付の部分は無視する。0 から 0.99988426 の値」
    // （https://support.microsoft.com/en-us/office/timevalue-function-0b615c12-33d8-4431-bf3d-f3eb6d186645）
    spec(
      "TIMEVALUE",
      Documented(["time_text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match value_arg(args, 0, ctx) {
          Text(s) =>
            match parse_datetime_text(s.trim(chars=" ").to_owned(), ctx.env) {
              Some(x) => num(x - x.floor())
              None => raise Fail(Value)
            }
          _ => raise Fail(Value)
        }
      }),
    ),
    // 根拠: CHAR の文書「1 から 255 の番号。文字はコンピューターの文字セット（Windows は ANSI）」
    // （https://support.microsoft.com/en-us/office/char-function-bbd249c8-b36e-4a91-8017-1c133f9b837a）
    spec(
      "CHAR",
      Documented(["number"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let k = num_arg(args, 0, ctx).floor()
        if k < 1.0 || k > 255.0 {
          raise Fail(Value)
        }
        Scalar(Text(ansi_to_unicode(k.to_int()).unsafe_to_char().to_string()))
      }),
    ),
    // 根拠: CODE の文書「最初の文字の、コンピューターの文字セットでの番号」
    // （https://support.microsoft.com/en-us/office/code-function-c32b692b-2ed0-4a04-bdd9-75640144b928）
    // FIXME: Windows-1252 に無い文字（日本語など）は Unicode の番号を返している。日本語の Windows の Excel は
    // Shift_JIS の番号を返すとされるが、確かめていない
    spec(
      "CODE",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let s = text_arg(args, 0, ctx)
        guard s.iter().next() is Some(c) else { raise Fail(Value) }
        num(unicode_to_ansi(c.to_int()).to_double())
      }),
    ),
    // 根拠: CLEAN の文書「7 ビットの ASCII の 0 から 31 を外す。127 などは外さない」
    // （https://support.microsoft.com/en-us/office/clean-function-26f3d7c5-475f-4a9c-90e5-4b8ba987ba41）
    spec(
      "CLEAN",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let buf = StringBuilder()
        for c in text_arg(args, 0, ctx) {
          if c.to_int() >= 32 {
            buf.write_char(c)
          }
        }
        Scalar(Text(buf.to_string()))
      }),
    ),
    // 根拠: REPLACE の文書（https://support.microsoft.com/en-us/office/replace-replaceb-functions-8d799074-2425-4a8a-84bc-82472868878a）。
    // start_num が 1 より小さいか num_chars が負なら #VALUE!（MID と同じにした。FIXME: 文書に無く、実機で確かめていない）
    spec(
      "REPLACE",
      Documented(["old_text", "start_num", "num_chars", "new_text"]),
      Native((args, ctx) => {
        check_argc(args, 4, 4)
        let s = text_arg(args, 0, ctx).to_array()
        let start = int_arg(args, 1, ctx)
        let count = int_arg(args, 2, ctx)
        let by = text_arg(args, 3, ctx)
        if start < 1 || count < 0 {
          raise Fail(Value)
        }
        let from = @cmp.minimum(start - 1, s.length())
        let to = @cmp.minimum(from + count, s.length())
        Scalar(
          Text(String::from_array(s[:from]) + by + String::from_array(s[to:])),
        )
      }),
    ),
    // 根拠: T の文書「文字ならその文字、ほかは空の文字列」
    // （https://support.microsoft.com/en-us/office/t-function-fb83aeec-45e7-4924-af95-53e073541228）。
    // 普通の式のセルでは、範囲は暗黙の交差でなく左上のセルを見る（Excel が保存した値で確かめた）
    spec(
      "T",
      Documented(["value"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let v = match eval(args[0], ctx) {
          Ref(s, r) if !ctx.array => need(cell_value(ctx, s, r.start))
          v => need(scalar(v, ctx, arg=args[0]))
        }
        match v {
          Text(s) => Scalar(Text(s))
          _ => Scalar(Text(""))
        }
      }),
    ),
    // 根拠: N の文書の表「数はその数、日付はシリアル値、TRUE は 1、FALSE は 0、エラー値はそのエラー値、ほかは 0」
    // （https://support.microsoft.com/en-us/office/n-function-a624cad1-3635-4208-b54a-29733d1278c9）
    spec(
      "N",
      Documented(["value"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match value_arg(args, 0, ctx) {
          Number(x) => num(x)
          Bool(x) => num(if x { 1.0 } else { 0.0 })
          _ => num(0.0)
        }
      }),
    ),
    // 根拠: UNICHAR の文書「0 か範囲の外の数は #VALUE!、サロゲートの半分は #N/A」
    // （https://support.microsoft.com/en-us/office/unichar-function-ffeb64f5-f131-44c6-b332-5cd72f0659b8）
    spec(
      "UNICHAR",
      Documented(["number"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let k = num_arg(args, 0, ctx).floor()
        if k < 1.0 || k > 1114111.0 {
          raise Fail(Value)
        }
        let k = k.to_int()
        if k >= 0xD800 && k <= 0xDFFF {
          raise Fail(NA)
        }
        Scalar(Text(k.unsafe_to_char().to_string()))
      }),
      prefix=Xlfn,
    ),
    // 根拠: UNICODE の文書（https://support.microsoft.com/en-us/office/unicode-function-adb74aaa-a2a5-4dde-aff6-966e4e81f16f）
    spec(
      "UNICODE",
      Documented(["text"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        guard text_arg(args, 0, ctx).iter().next() is Some(c) else {
          raise Fail(Value)
        }
        num(c.to_int().to_double())
      }),
      prefix=Xlfn,
    ),
    // 根拠: FIXED の文書「decimals を省くと 2。負なら小数点の左で丸める。no_commas が FALSE か省略なら桁区切りを付ける」
    // （https://support.microsoft.com/en-us/office/fixed-function-ffd5723c-324c-45e9-8b96-e41be2a8274a）
    spec(
      "FIXED",
      Documented(["number", "[decimals]", "[no_commas]"]),
      Native((args, ctx) => {
        check_argc(args, 1, 3)
        let x = num_arg(args, 0, ctx)
        let d = if absent(args, 1) {
          2
        } else {
          int_trunc(num_arg(args, 1, ctx))
        }
        if d > 127 {
          raise Fail(Value)
        }
        let commas = absent(args, 2) || !bool_arg(args, 2, ctx)
        Scalar(Text(fixed_text(x, d, commas)))
      }),
    ),
    spec(
      "NUMBERVALUE",
      Documented(["Text", "[Decimal_separator]", "[Group_separator]"]),
      Native((args, ctx) => fn_numbervalue(args, ctx)),
      prefix=Xlfn,
    ),
    // 根拠: IS 関数の文書「ISERR は #N/A のほかのエラー値、ISNONTEXT は文字でないもの（空のセルも）、ISREF は参照」
    // （https://support.microsoft.com/en-us/office/is-functions-0f2d7971-6019-40a0-a171-f2d869135665）
    spec(
      "ISERR",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => v is Error(e) && e != NA)),
    ),
    spec(
      "ISNONTEXT",
      Documented(["value"]),
      Native((args, ctx) => is_fn(args, ctx, v => !(v is Text(_)))),
    ),
    spec(
      "ISREF",
      Documented(["value"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let r = eval(args[0], ctx)
        // FIXME: 範囲の和と 3D 参照を TRUE にしたのは文書に無い（参照の集まりなので参照とみなした）
        Scalar(Bool(r is (Ref(_, _) | Refs(_, _) | Ref3d(_, _))))
      }),
      position_args=First,
    ),
    // 根拠: TYPE の文書の表「数 1、文字 2、論理値 4、エラー値 16、配列 64、複合データ 128」
    // （https://support.microsoft.com/en-us/office/type-function-45b4e688-4bc3-48b3-a105-ffa892995899）
    spec(
      "TYPE",
      Documented(["value"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let v = eval(args[0], ctx)
        let t = match v {
          Arr(_) => 64
          Lambda(_) => 128
          // FIXME: 複数のセルの参照を 64 にしている。文書に無く、実機で確かめていない
          Ref(_, r) if r.start != r.end => 64
          _ => {
            let x : @core.Value = scalar(v, ctx) catch {
              Fail(e) => Error(e)
              Lift(_, _) => Error(Value)
            }
            match x {
              Number(_) | Empty => 1
              Text(_) => 2
              Bool(_) => 4
              Error(_) => 16
            }
          }
        }
        num(t.to_double())
      }),
    ),
    // 根拠: ERROR.TYPE の文書の表「#NULL! 1、#DIV/0! 2、#VALUE! 3、#REF! 4、#NAME? 5、#NUM! 6、#N/A 7、ほかは #N/A」
    // （https://support.microsoft.com/en-us/office/error-type-function-10958677-7c8d-44f7-ae77-b9a9ee6eefaa）
    // FIXME: #SPILL! の 9 と #CALC! の 14 は文書の表に無く、実機で確かめていない
    spec(
      "ERROR.TYPE",
      Documented(["error_val"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        match arg_value(args[0], ctx) {
          Error(e) =>
            num(
              (match e {
                Null => 1
                Div0 => 2
                Value => 3
                Ref => 4
                Name => 5
                Num => 6
                NA => 7
                Spill => 9
                Calc => 14
              }).to_double(),
            )
          _ => raise Fail(NA)
        }
      }),
    ),
    // 根拠: TRANSPOSE の文書「縦の範囲を横に、横を縦にする。元の 1 行目が新しい 1 列目」
    // （https://support.microsoft.com/en-us/office/transpose-function-ed039415-ed8a-4a81-93e9-4b6dfac76027）
    spec(
      "TRANSPOSE",
      Documented(["array"]),
      Native((args, ctx) => {
        check_argc(args, 1, 1)
        let g = grid_arg(args, 0, ctx)
        let h = g.length()
        let w = g[0].length()
        Arr(Array::makei(w, j => Array::makei(h, i => g[i][j])))
      }),
    ),
    spec(
      "ADDRESS",
      Documented(["row_num", "column_num", "[abs_num]", "[a1]", "[sheet_text]"]),
      Native((args, ctx) => fn_address(args, ctx)),
    ),
  ]
}

///|
/// SHEET。
/// 根拠: SHEET の文書「value を省くと式のあるシートの番号。正しい参照でなければ #REF!、正しいシート名でなければ #N/A」
/// （https://support.microsoft.com/en-us/office/sheet-function-44718b6f-8b87-47a1-a9d6-b701c06cff24）。
/// FIXME: グラフのシートなどのワークシートでないシートも数えるが、ブックのモデルはワークシートだけを持つ。
/// 文字でも参照でもない値（数など）は、その文字の名前のシートとして探す（実機で確かめていない）
fn impl_sheet(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 0, 1)
  let name = if absent(args, 0) {
    ctx.env.sheet
  } else {
    match eval(args[0], ctx) {
      Ref(s, _) => s
      Scalar(Error(e)) => raise Fail(e)
      v => to_text(need(scalar(v, ctx)))
    }
  }
  let names = (ctx.env.sheet_names)()
  match names.search_by(n => n.to_lower() == name.to_lower()) {
    Some(i) => num((i + 1).to_double())
    None => raise Fail(NA)
  }
}

///|
/// WEEKNUM(serial_number, [return_type])。return_type は週の始まりの曜日（1 か省略は日曜、2 と 11 は月曜、12〜16 は
/// 火曜〜土曜、17 は日曜）で、1 月 1 日を含む週を第 1 週とする。21 は ISO 8601 の週。ほかは #NUM!。
/// 根拠: WEEKNUM の文書（https://support.microsoft.com/en-us/office/weeknum-function-e5c43a03-b4ab-426c-b411-b18c13c75340）。
fn fn_weeknum(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 2)
  let s = date_serial_arg(args, 0, ctx)
  let t = if absent(args, 1) { 1 } else { int_trunc(num_arg(args, 1, ctx)) }
  // 週の始まりの曜日（0 が日曜）
  let start = match t {
    1 | 17 => 0
    2 | 11 => 1
    12 => 2
    13 => 3
    14 => 4
    15 => 5
    16 => 6
    21 => return num(iso_week(s).to_double())
    _ => raise Fail(Num)
  }
  let d = date_of(s)
  let jan1 = date_serial({ year: d.year, month: 1, day: 1, })
  // 1 月 1 日の曜日の、週の始まりからのずれ
  let offset = (dow(jan1) - start + 7) % 7
  // 1900-01-00（シリアル値 0）は 1 月 1 日より前なので 0 週目。根拠は Excel が保存した値（WEEKNUM(0,1) が 0）
  num(((s - jan1 + offset).to_double() / 7.0).floor() + 1.0)
}

///|
/// 日曜を 0 とする曜日。WEEKDAY と同じく @core.weekday で数える（シリアル値 1 は日曜で、偽の 1900-02-29 の前も続けて数える）。
fn dow(serial : Int32) -> Int32 raise Fail {
  match @core.weekday(serial) {
    Some(w) => w.index()
    None => raise Fail(Num)
  }
}

///|
fn date_serial(d : @core.Date) -> Int32 raise Fail {
  match @core.date_to_serial(d.year, d.month, d.day) {
    Some(s) => s
    None => raise Fail(Num)
  }
}

///|
/// ISO 8601 の週の番号。週は月曜から始まり、その年の木曜を含む週が、その年の週。
/// 根拠: ISOWEEKNUM の文書（https://support.microsoft.com/en-us/office/isoweeknum-function-1c2d0afe-d25b-4ab1-8894-8d0520e90e0e）。
fn iso_week(serial : Int32) -> Int32 raise Fail {
  // 月曜を 0 とする曜日
  let wd = (dow(serial) + 6) % 7
  let thursday = serial - wd + 3
  // 1900 年の第 1 週より前（シリアル値 0 と 1）は、1899 年の最後の週。根拠は Excel が保存した値（ISOWEEKNUM(0) と
  // ISOWEEKNUM(1) が 52）
  if thursday < 1 {
    return 52
  }
  let y = date_of(thursday).year
  let jan1 = date_serial({ year: y, month: 1, day: 1, })
  (thursday - jan1) / 7 + 1
}

///|
/// 360 日の暦での日数。euro が偽なら米国（NASD）の方式、真ならヨーロッパの方式。
/// 根拠: DAYS360 の文書「米国の方式: 始まりが月末なら 30 日にする。終わりが月末で、始まりが 30 日より前なら翌月の
/// 1 日、ほかは 30 日にする。ヨーロッパの方式: 31 日を 30 日にする」。
/// FIXME: 文書のとおり、終わりの日は 31 日に限らず月末（2 月 28 日など）を直している。Excel が 31 日だけを直すかは
/// 確かめていない
fn days360(s : @core.Date, e : @core.Date, euro : Bool) -> Int32 {
  let mut d1 = s.day
  let mut d2 = e.day
  let mut m2 = e.month
  let mut y2 = e.year
  if euro {
    if d1 == 31 {
      d1 = 30
    }
    if d2 == 31 {
      d2 = 30
    }
  } else {
    if d1 == @core.days_in_month(s.year, s.month) {
      d1 = 30
    }
    if d2 == @core.days_in_month(e.year, e.month) {
      if d1 < 30 {
        d2 = 1
        m2 += 1
        if m2 > 12 {
          m2 = 1
          y2 += 1
        }
      } else {
        d2 = 30
      }
    }
  }
  (y2 - s.year) * 360 + (m2 - s.month) * 30 + (d2 - d1)
}

///|
/// YEARFRAC(start_date, end_date, [basis])。basis は 0 か省略が米国の 30/360、1 が実日数/実日数、2 が実日数/360、
/// 3 が実日数/365、4 がヨーロッパの 30/360。日付は整数に切り捨て、順は問わない。basis が 0 から 4 の外なら #NUM!。
/// 根拠: YEARFRAC の文書（https://support.microsoft.com/en-us/office/yearfrac-function-3844141e-c76d-4143-82b6-208454ddc6a8）。
/// FIXME: basis 1 の、2 年以上にまたがるときの年の長さ（またがる年の日数の平均）は文書に無く、実機で確かめていない
fn fn_yearfrac(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 3)
  // basis を日付より先に読み、範囲も先に確かめる。根拠: Excel が保存した値。公開のテストのブック（pycel の
  // tests/fixtures/yearfrac.xlsx）で、basis が範囲の外か論理値で日付がエラー値の式は、basis の誤り（#NUM! か #VALUE!）だった
  // （2026-12-06 に確かめた）。文書に順は書かれていない
  let basis = if absent(args, 2) { 0 } else { int_trunc(num_arg(args, 2, ctx)) }
  if basis < 0 || basis > 4 {
    raise Fail(Num)
  }
  let a = date_serial_arg(args, 0, ctx)
  let b = date_serial_arg(args, 1, ctx)
  num(year_frac(a, b, basis))
}

///|
/// YEARFRAC の basis 0（米国式の 30/360）の日数。s は e より前。DAYS360 の米国式（days360）と月末の扱いが違い、
/// 終わりの日が月末でも翌月の 1 日にしない。
/// - 両方の日が 31 なら両方 30、始まりの日だけが 31 なら始まりを 30
/// - 始まりの日が 30 で終わりの日が 31 なら、終わりを 30
/// - 両方が 2 月の末日なら両方 30、始まりだけが 2 月の末日なら始まりを 30
/// 根拠: Excel が保存した値。公開のテストのブック（pycel の tests/fixtures/yearfrac.xlsx）の basis 0 の式が、days360 で
/// 5 件食い違い（2001-10-19 から 2003-02-28 で、Excel は 489 日、days360 は 492 日）、この決め方で全部合った（2026-12-06）。
/// FIXME: 決め方は YEARFRAC の文書に無い。保存値に合わせたもので、ほかの組み合わせは確かめていない
fn year_frac_us_days(s : @core.Date, e : @core.Date) -> Int32 {
  let feb_end = (d : @core.Date) => {
    d.month == 2 && d.day == @core.days_in_month(d.year, 2)
  }
  let mut d1 = s.day
  let mut d2 = e.day
  if d1 == 31 && d2 == 31 {
    d1 = 30
    d2 = 30
  } else if d1 == 31 {
    d1 = 30
  } else if d1 == 30 && d2 == 31 {
    d2 = 30
  } else if feb_end(s) && feb_end(e) {
    d1 = 30
    d2 = 30
  } else if feb_end(s) {
    d1 = 30
  }
  (e.year - s.year) * 360 + (e.month - s.month) * 30 + (d2 - d1)
}

///|
/// a から b までを、basis の数え方で年の割合にする（YEARFRAC）。順は問わない。basis が 0 から 4 の外なら #NUM!。
fn year_frac(a : Int32, b : Int32, basis : Int32) -> Double raise Fail {
  let (s, e) = if a <= b { (a, b) } else { (b, a) }
  let ds = date_of(s)
  let de = date_of(e)
  let days = (e - s).to_double()
  match basis {
    0 => year_frac_us_days(ds, de).to_double() / 360.0
    4 => days360(ds, de, true).to_double() / 360.0
    2 => days / 360.0
    3 => days / 365.0
    1 => {
      let one_year_later = date_serial({
        year: ds.year + 1,
        month: ds.month,
        day: @cmp.minimum(ds.day, @core.days_in_month(ds.year + 1, ds.month)),
      })
      let len = if de.year == ds.year {
        if @core.is_leap_year(ds.year) {
          366.0
        } else {
          365.0
        }
      } else if e <= one_year_later {
        // 1 年の中なら、間に 2 月 29 日があれば 366 日
        if has_feb29(ds, de) {
          366.0
        } else {
          365.0
        }
      } else {
        let first = date_serial({ year: ds.year, month: 1, day: 1, })
        let last = date_serial({ year: de.year + 1, month: 1, day: 1, })
        (last - first).to_double() / (de.year - ds.year + 1).to_double()
      }
      days / len
    }
    _ => raise Fail(Num)
  }
}

///|
/// s から e までの間（両端を含む）に 2 月 29 日があるか。
fn has_feb29(s : @core.Date, e : @core.Date) -> Bool {
  for y = s.year; y <= e.year; y = y + 1 {
    if @core.is_leap_year(y) {
      let after_start = y > s.year ||
        s.month < 2 ||
        (s.month == 2 && s.day <= 29)
      let before_end = y < e.year ||
        e.month > 2 ||
        (e.month == 2 && e.day >= 29)
      if after_start && before_end {
        return true
      }
    }
  }
  false
}

///|
/// Windows-1252 の 0x80〜0x9F の文字（Unicode）。決まっていない番号は 0。
let cp1252_high : Array[Int32] = [
  0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160,
  0x2039, 0x0152, 0, 0x017D, 0, 0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013,
  0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178,
]

///|
/// CHAR の番号（Windows-1252）を Unicode の番号にする。
fn ansi_to_unicode(k : Int32) -> Int32 {
  if k >= 0x80 && k <= 0x9F && cp1252_high[k - 0x80] != 0 {
    cp1252_high[k - 0x80]
  } else {
    k
  }
}

///|
/// Unicode の番号を Windows-1252 の番号にする。無ければ Unicode の番号のまま。
fn unicode_to_ansi(u : Int32) -> Int32 {
  for i, c in cp1252_high {
    if c == u && c != 0 {
      return 0x80 + i
    }
  }
  u
}

///|
/// x を小数 d 桁（負なら小数点の左）に丸めた文字。commas なら整数部に 3 桁ごとの `,` を入れる。
fn fixed_text(x : Double, d : Int32, commas : Bool) -> String {
  let r = round_digits("ROUND", x, d)
  let places = @cmp.maximum(d, 0)
  let a = r.abs()
  let int_part = a.floor()
  // 小数部は places 桁の整数にする（15 桁より下は 0 で埋める）
  let shown = @cmp.minimum(places, 15)
  let mut frac = ((a - int_part) * @math.pow(10.0, shown.to_double())).round()
  let mut whole = int_part
  if frac >= @math.pow(10.0, shown.to_double()) {
    whole += 1.0
    frac = 0.0
  }
  // 1e15 以上は 15 桁に丸め、残りの桁と小数部を 0 にする。根拠は保存値
  // （FIXED("123456789076754345682.2121234567832131341",3) が "123,456,789,076,754,000,000.000"）
  let digits = if whole >= 1.0e15 {
    let mut n = @math.log10(whole).floor().to_int() + 1
    let mut m = (whole / @math.pow(10.0, (n - 15).to_double())).round()
    if m >= 1.0e15 {
      m = m / 10.0
      n += 1
    }
    frac = 0.0
    m.to_int64().to_string() + "0".repeat(n - 15)
  } else {
    whole.to_int64().to_string()
  }
  let buf = StringBuilder()
  if r < 0.0 {
    buf.write_char('-')
  }
  for i, c in digits {
    if commas && i > 0 && (digits.length() - i) % 3 == 0 {
      buf.write_char(',')
    }
    buf.write_char(c)
  }
  if places > 0 {
    buf.write_char('.')
    let f = frac.to_int64().to_string()
    for _ in 0..<(shown - f.length()) {
      buf.write_char('0')
    }
    buf.write_string(f)
    for _ in 0..<(places - shown) {
      buf.write_char('0')
    }
  }
  buf.to_string()
}

///|
/// NUMBERVALUE(text, [decimal_separator], [group_separator])。区切りを省くと `.` と `,`（en-US）。
/// 根拠: NUMBERVALUE の文書「区切りは最初の 1 文字だけ使う。空の文字は 0。空白は無視する。小数点が 2 つ以上か、
/// 小数点の後に桁区切りがあれば #VALUE!。小数点の前の桁区切りは無視する。末尾の % は 1 つごとに 100 で割る」
/// （https://support.microsoft.com/en-us/office/numbervalue-function-1b05c8cf-2bfa-4437-af70-596c7ea7d879）。
/// FIXME: 区切りを省いたときは Excel では今のロケールの区切りを使う。ここでは en-US に固定している
fn fn_numbervalue(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 1, 3)
  let text = text_arg(args, 0, ctx)
  let first = (i : Int32, default : Char) => {
    if absent(args, i) {
      default
    } else {
      match text_arg(args, i, ctx).iter().next() {
        Some(c) => c
        None => raise Fail(Value)
      }
    }
  }
  let dec = first(1, '.')
  let group = first(2, ',')
  // 渡した小数点と桁区切りが同じ文字なら #VALUE!。桁区切りを省いて既定の "," と重なるときは、小数点として読む。
  // 根拠は Excel が保存した値（NUMBERVALUE("(2500.27)",".",".,") が #VALUE!、NUMBERVALUE("(2500,27E+6%)%",",") が -250027）
  if !absent(args, 2) && dec == group {
    raise Fail(Value)
  }
  let buf = StringBuilder()
  let mut seen_dec = false
  let mut percent = 0
  // 数を囲む括弧は負の数。% は括弧の中と外のどちらにも付けられる。根拠は Excel が保存した値
  // （NUMBERVALUE("(2.500,27)",",",".") が -2500.27、NUMBERVALUE("(2,500.27%)%") が -0.250027）
  let mut opened = false
  let mut closed = false
  for c in text {
    if c == ' ' {
      continue
    } else if c == '(' && !opened && buf.is_empty() && percent == 0 {
      opened = true
    } else if c == ')' && opened && !closed {
      closed = true
    } else if (percent > 0 || closed) && c != '%' {
      raise Fail(Value)
    } else if c == '%' {
      percent += 1
    } else if c == dec {
      if seen_dec {
        raise Fail(Value)
      }
      seen_dec = true
      buf.write_char('.')
    } else if c == group {
      if seen_dec {
        raise Fail(Value)
      }
    } else {
      buf.write_char(c)
    }
  }
  let s = buf.to_string()
  // 括弧の中の符号は #VALUE!。根拠は Excel が保存した値（NUMBERVALUE("(-2500.27E+2%)%") が #VALUE!）
  if opened && (!closed || s.has_prefix("-") || s.has_prefix("+")) {
    raise Fail(Value)
  }
  if s == "" {
    return num(0.0)
  }
  match plain_number(s) {
    Some(x) => {
      let x = x / @math.pow(100.0, percent.to_double())
      num(if opened { -x } else { x })
    }
    None => raise Fail(Value)
  }
}

///|
/// ADDRESS(row_num, column_num, [abs_num], [a1], [sheet_text])。abs_num は 1 か省略が絶対、2 が行だけ絶対、
/// 3 が列だけ絶対、4 が相対。a1 が FALSE なら R1C1 の形。
/// 根拠: ADDRESS の文書（https://support.microsoft.com/en-us/office/address-function-d0c26c0d-3991-446b-8de4-ab46431d4f89）。
/// FIXME: 行と列の番号が範囲の外のときと、abs_num が 1〜4 の外のときの #VALUE! は文書に無く、実機で確かめていない
fn fn_address(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  check_argc(args, 2, 5)
  let row = int_trunc(num_arg(args, 0, ctx))
  let col = int_trunc(num_arg(args, 1, ctx))
  let abs = if absent(args, 2) { 1 } else { int_trunc(num_arg(args, 2, ctx)) }
  let a1 = absent(args, 3) || bool_arg(args, 3, ctx)
  if row < 1 ||
    row > @core.MAX_ROWS ||
    col < 1 ||
    col > @core.MAX_COLS ||
    abs < 1 ||
    abs > 4 {
    raise Fail(Value)
  }
  let abs_row = abs == 1 || abs == 2
  let abs_col = abs == 1 || abs == 3
  let cell = if a1 {
    (if abs_col { "$" } else { "" }) +
    @core.col_to_letters(col - 1) +
    (if abs_row { "$" } else { "" }) +
    row.to_string()
  } else {
    "R" +
    (if abs_row { row.to_string() } else { "[\{row}]" }) +
    "C" +
    (if abs_col { col.to_string() } else { "[\{col}]" })
  }
  if absent(args, 4) {
    return Scalar(Text(cell))
  }
  let sheet = text_arg(args, 4, ctx)
  // 空の名前は引用しない。A1 の形では、先頭の [ブック名] を引用するかの判定から外す。根拠は Excel が保存した値
  // （sheet_text が "" なら "!C1"、"[Book1]Sheet1" なら "[Book1]Sheet1!$C2"、"*b?u*" なら "'*b?u*'!R[3]C[4]"）。
  // R1C1 の形では角かっこが相対の番地を表すので外さない（文書の例 ADDRESS(2,3,1,FALSE,"[Book1]Sheet1") が
  // "'[Book1]Sheet1'!R2C3"）
  let name = match sheet.find("]") {
    Some(i) if a1 && sheet.has_prefix("[") =>
      sheet.clamped_view(start=i + 1).to_owned()
    _ => sheet
  }
  let prefix = if sheet != "" && sheet_needs_quote(name) {
    quoted_sheet_name(sheet)
  } else {
    sheet
  }
  Scalar(Text(prefix + "!" + cell))
}
