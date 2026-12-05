///|
/// xcel の CLI の入口。ファイルの読み書きと手元の日付の取得だけをし、引数の解釈は parse_command、
/// 出力の組み立ては execute に任せる（どちらもファイルに触れないので、テストで直に呼べる）。
async fn main {
  let args = @env.args()[1:].to_owned()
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
  let remote = Ok(parse_remote(args)) catch { e => Err(e) }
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
  let result = try {
    let command = parse_command(args)
    let inputs : Map[String, Bytes] = Map([])
    for path in command.inputs() {
      inputs[path] = @fs.read_binary(path)
    }
    let today = if command.needs_today() { local_today() } else { 0 }
    let out = execute(command, path => inputs.get(path).unwrap(), today~)
    if out.file is Some((path, bytes)) {
      let f = @fs.create(path, allow_existing=true)
      f.write(bytes)
      f.close()
    }
    Ok(out.stdout)
  } catch {
    e => Err(e)
  }
  match result {
    Ok(stdout) => println(stdout)
    Err(e) => {
      eprintln(error_json(e))
      @env.exit(1)
    }
  }
}

///|
/// 手元の時刻帯での今日の日付のシリアル値。Excel の TODAY() も手元の日付を返す。
/// 標準ライブラリに時刻帯を読む関数が無いので、`date` コマンドに聞く（UTC で数えると、日本の朝 9 時までは前の日になる）。
async fn local_today() -> Int32 {
  let r = @process.run("date", ["+%Y-%m-%d"], stdout=Collect)
  guard r.exit_code == 0 else {
    raise UsageError("could not read today's date; pass --today yyyy-mm-dd")
  }
  parse_today(r.stdout_text().trim().to_owned()) catch {
    _ =>
      raise UsageError("could not read today's date; pass --today yyyy-mm-dd")
  }
}
