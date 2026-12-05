///|
/// xcel の CLI の入口。ファイルの読み書きだけをし、引数の解釈は parse_command、
/// 出力の組み立ては execute に任せる（どちらもファイルに触れないので、テストで直に呼べる）。
async fn main {
  let args = @env.args()[1:].to_owned()
  let result = try {
    let command = parse_command(args)
    let out = execute(command, @fs.read_binary(command.input()))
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
