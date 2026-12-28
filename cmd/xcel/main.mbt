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
    Shot(c) => {
      let done = run_shot(c) catch {
        e => {
          eprintln(error_json(e))
          @env.exit(1)
        }
      }
      if done.warning is Some(w) {
        eprintln(w)
      }
      println(done.out)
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
  if command.query() is Some((path, query, today)) {
    let answered = run_read(path, query, today) catch {
      e => {
        eprintln(error_json(e))
        @env.exit(1)
      }
    }
    if answered is Some((out, code, to_stderr)) {
      if code == 0 && command is Drawing(graph=true, ..) {
        check_graph_reply(out) catch {
          e => {
            eprintln(error_json(e))
            @env.exit(1)
          }
        }
      }
      let out = if code == 0 && command is Drawing(out=Some(dir), ..) {
        extract_media(path, out, dir) catch {
          e => {
            eprintln(error_json(e))
            @env.exit(1)
          }
        }
      } else {
        out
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
    match command {
      Drawing(path~, out=Some(dir), ..) =>
        Ok({ ..out, stdout: extract_media(path, out.stdout, dir), })
      _ => Ok(out)
    }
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

///|
/// `xcel drawing --out dir` の画像の書き出し。答え reply の画像の部品を、ブックのファイル path から読んで dir に書き、
/// 答えに "files" を足した文字を返す。サーバーが答えたときも、画像はファイルから読む（xcel は xl/media を書き換えない）。
/// 先に全部の書く先が無いことを確かめ、1 つでもあれば何も書かずに断る。書くのはまだ無いときだけ作る 1 回（create_file）。
async fn extract_media(path : String, reply : String, dir : String) -> String {
  let reply = @json.parse(reply) catch {
    _ => raise UsageError("図の答えが JSON でない")
  }
  let files = media_targets(reply, dir)
  let is_dir = (@fs.kind(dir) catch { _ => Unknown }) is Directory
  guard is_dir else {
    raise UsageError(
      "--out の \{dir} はフォルダでないか、無い。フォルダは作らないので、先に作る",
    )
  }
  let taken = []
  for f in files {
    if @fs.exists(f.1) {
      taken.push(f.1)
    }
  }
  if !taken.is_empty() {
    raise UsageError(
      "書き出す先に同じ名前のファイルが既にある（\{taken.join(", ")}）。上書きしないので、別のフォルダを渡すか、消してから書き出す",
    )
  }
  let parts = @xlsx.read_parts(@fs.read_binary(path), files.map(f => f.0))
  let written = []
  for i, p in parts {
    // 確かめた後に同じ名前ができたときなど、途中で止まったら、書けた分を伝える（消さない。書いたのは画像だけ）
    create_file(files[i].1, p.1) catch {
      e => {
        let done = if written.is_empty() {
          "まだ何も書いていない"
        } else {
          "書いたのは \{written.join(", ")}"
        }
        let why = match e {
          UsageError(m) => m
          e => "\{e}"
        }
        raise UsageError(
          "\{files[i].1} を書けなかった（\{done}）: \{why}",
        )
      }
    }
    written.push(files[i].1)
  }
  with_files(reply, files).stringify()
}
