///|
/// TIME(hour, minute, second)。小数部は切り捨て、合わせた秒を 1 日の割合にする。1 日を超えた分は捨てる。
/// 根拠: TIME の文書「hour は 23 を超えると 24 で割った余り。minute と second は 59 を超えると時と分へ繰り上げる。
/// 引数は 0〜32767」（https://support.microsoft.com/en-us/office/time-function-9a5aff99-8f7d-4611-845e-747d0b8d5457）。
/// FIXME: 合わせた秒が負になるときと、引数が 32767 を超えるときの #NUM! は、実機で確かめていない。
fn fn_time(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let h = int_trunc(num_arg(args, 0, ctx))
  let m = int_trunc(num_arg(args, 1, ctx))
  let s = int_trunc(num_arg(args, 2, ctx))
  if h > 32767 || m > 32767 || s > 32767 {
    raise Fail(Num)
  }
  let total = h.to_double() * 3600.0 + m.to_double() * 60.0 + s.to_double()
  if total < 0.0 {
    raise Fail(Num)
  }
  let day = total / 86400.0
  num(day - day.floor())
}

///|
/// 時刻の部分の関数（HOUR、MINUTE、SECOND）が返すもの。
priv enum TimePart {
  Hour
  Minute
  Second
}

///|
/// HOUR、MINUTE、SECOND。シリアル値の小数部（時刻）を秒で丸めて分ける。文字列の時刻は読んでから分ける。
/// 根拠: HOUR の文書（https://support.microsoft.com/en-us/office/hour-function-a3afa879-86cb-4339-b1b5-2dd2d7310ac7）。
/// FIXME: 負の値の #NUM! は、文書に無く、実機で確かめていない。
fn fn_time_part(
  part : TimePart,
  args : Array[Expr],
  ctx : Ctx,
) -> Val raise Fail {
  let x = num_arg(args, 0, ctx)
  guard @core.serial_to_datetime(x) is Some(t) else { raise Fail(Num) }
  num(
    (match part {
      Hour => t.hour
      Minute => t.minute
      Second => t.second
    }).to_double(),
  )
}

///|
/// DAYS(end_date, start_date)。両方の日付の小数部（時刻）を捨ててから引く。
/// 根拠: DAYS の文書「日付が文字列なら DATEVALUE で読む。範囲の外の日付は #NUM!、読めない文字列は #VALUE!」
/// （https://support.microsoft.com/en-us/office/days-function-57740535-d549-4395-8728-0f07bff0b9df）。
/// FIXME: 小数部を捨てることは、文書に無く、実機で確かめていない。
fn fn_days(args : Array[Expr], ctx : Ctx) -> Val raise Fail {
  let e = date_serial_arg(args, 0, ctx)
  let s = date_serial_arg(args, 1, ctx)
  num((e - s).to_double())
}
