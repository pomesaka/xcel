///|
/// xcel の CLI の入口。ファイルの読み書きと手元の日付の取得だけをし、引数の解釈は parse_cli、
/// 出力の組み立ては execute に任せる（どちらもファイルに触れないので、テストで直に呼べる）。
async fn main {
  let args = @env.args()[1:].to_owned()
  let cli = parse_cli(args) catch {
    e => {
      eprintln(error_json(e))
      @env.exit(1)
    }
  }
  let command = match cli {
    Help(topic) => {
      println(help_text(topic))
      return
    }
    // channel と channels は、ブックに依らずサーバーのチャネルを扱う
    Channel(c) => {
      run_channel_command(c) catch {
        e => {
          eprintln(error_json(e))
          @env.exit(1)
        }
      }
      return
    }
    // サーバーを通すコマンド。返事は 2xx でなくても標準出力に出し、終了コードで成否を返す
    Remote(cmd) => {
      let (out, code, to_stderr) = run_remote_parse(cmd) catch {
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
    Local(command) => command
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
    match out.file {
      Some(Replace(path, bytes)) => write_file(path, bytes)
      Some(CreateNew(path, bytes)) => create_file(path, bytes)
      None => ()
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

///|
/// bytes をファイル path に書く。あれば置き換える。
async fn write_file(path : String, bytes : Bytes) -> Unit {
  let f = @fs.create(path, allow_existing=true)
  defer f.close()
  f.write(bytes)
}

///|
/// bytes を、まだ無いファイル path に作って書く。あるか、フォルダが無ければ理由を UsageError で返す。
/// 作った後の書き込みに失敗したら、作ったファイルを消す（残すと、次の xcel new が「既にある」で断るため）。
async fn create_file(path : String, bytes : Bytes) -> Unit {
  let f = @fs.create(path, allow_existing=false) catch {
    @os_error.OsError(AlreadyExists, ..) =>
      raise UsageError(
        "\{path} は既にある。上書きしないので、別の名前にするか、消してから作る",
      )
    @os_error.OsError(NotFound, ..) =>
      raise UsageError(
        "\{path} のフォルダが無い。フォルダは作らないので、先に作る",
      )
    e => raise e
  }
  // 後に書いたものが先に走るので、閉じてから消す
  errdefer @fs.remove(path, allow_missing=true)
  defer f.close()
  f.write(bytes)
}
