///|
/// xcel の CLI の入口。ファイルの読み書きと手元の日付の取得だけをし、引数の解釈は parse_command、
/// 出力の組み立ては execute に任せる（どちらもファイルに触れないので、テストで直に呼べる）。
async fn main {
  let args = @env.args()[1:].to_owned()
  // 使い方は、どのコマンドの解釈よりも先に見る（サーバーを通すコマンドの --help を、知らないフラグとして断らない）
  if help_of(args) is Some(help) {
    println(execute(help, _ => b"").stdout)
    return
  }
  // channel と channels は、ブックに依らずサーバーのチャネルを扱う
  match (Ok(parse_channel_command(args)) catch { e => Err(e) }) {
    Ok(Some(c)) => {
      run_channel_command(c) catch {
        e => {
          eprintln(error_json(e))
          @env.exit(1)
        }
      }
      return
    }
    Ok(None) => ()
    Err(e) => {
      eprintln(error_json(e))
      @env.exit(1)
    }
  }
  // set、changes、save は動いているサーバーを通す。返事は 2xx でなくても標準出力に出し、終了コードで成否を返す
  // set --cells - は、本文の JSON を標準入力から読む
  let stdin = if reads_stdin(args) {
    Some(
      @utf8.decode_lossy(
        @stdio.stdin.read_all() catch {
          e => {
            eprintln(error_json(e))
            @env.exit(1)
          }
        },
      ),
    )
  } else {
    None
  }
  let remote = Ok(parse_remote(args, stdin?)) catch { e => Err(e) }
  match remote {
    Ok(Some(cmd)) => {
      let (out, code, to_stderr) = run_remote(cmd) catch {
        e => {
          eprintln(error_json(e))
          @env.exit(1)
        }
      }
      if to_stderr {
        eprintln(out)
      } else {
        println(out)
      }
      if code != 0 {
        @env.exit(code)
      }
      return
    }
    Err(e) => {
      eprintln(error_json(e))
      @env.exit(1)
    }
    Ok(None) => ()
  }
  let command = parse_command(args) catch {
    e => {
      eprintln(error_json(e))
      @env.exit(1)
    }
  }
  // 読むコマンドは、そのブックを開いた xcel-serve があればその今の値で答える（保存していない書き込みも入る）。無ければファイルを読む
  if command is Query(path~, query~, today~) {
    let answered = run_read(path, query, today) catch {
      e => {
        eprintln(error_json(e))
        @env.exit(1)
      }
    }
    if answered is Some((out, code, to_stderr)) {
      if to_stderr {
        eprintln(out)
      } else {
        println(out)
      }
      if code != 0 {
        @env.exit(code)
      }
      return
    }
  }
  let result = try {
    let inputs : Map[String, Bytes] = Map([])
    for path in command.inputs() {
      inputs[path] = @fs.read_binary(path)
    }
    let now = if command.needs_today() { local_now() } else { 0.0 }
    let out = execute(
      command,
      path => inputs.get(path).unwrap(),
      now~,
      locale=@local.locale(),
    )
    if out.file is Some((path, bytes)) {
      let f = @fs.create(path, allow_existing=true)
      f.write(bytes)
      f.close()
    }
    Ok(out)
  } catch {
    e => Err(e)
  }
  match result {
    Ok(out) => {
      println(out.stdout)
      if out.failed {
        @env.exit(1)
      }
    }
    Err(e) => {
      eprintln(error_json(e))
      @env.exit(1)
    }
  }
}

///|
/// 手元の時刻帯での今の日付と時刻のシリアル値。Excel の TODAY() と NOW() も手元の時刻を返す。
/// 標準ライブラリに時刻帯を読む関数が無いので、`date` コマンドに聞く（UTC で数えると、日本の朝 9 時までは前の日になる）。
async fn local_now() -> Double {
  let bad = UsageError("could not read today's date; pass --today yyyy-mm-dd")
  let r = @process.run("date", ["+%Y-%m-%d %H %M %S"], stdout=Collect)
  guard r.exit_code == 0 else { raise bad }
  guard r.stdout_text().trim().split(" ").to_array() is [d, h, mi, s] else {
    raise bad
  }
  let day = parse_today(d.to_owned()) catch { _ => raise bad }
  let int = fn(v : StringView) raise UsageError {
    @string.parse_int(v, radix=10) catch {
      _ => raise bad
    }
  }
  day.to_double() + @core.time_to_fraction(int(h), int(mi), int(s).to_double())
}
