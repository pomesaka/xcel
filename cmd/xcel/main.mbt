///|
/// xcel の CLI の入口。コマンドの解釈と出力だけを持ち、処理は src/ のパッケージに置く。
async fn main {
  let args = @env.args()
  match args[1:] {
    ["resave", input, output] => {
      let bytes = @fs.read_binary(input)
      let archive = @zip.read_all(bytes)
      let out = @zip.write(archive, preserve=true)
      let f = @fs.create(output, allow_existing=true)
      f.write(out)
      f.close()
      println(
        "{\"entries\": \{archive.entries().length()}, \"in\": \{bytes.length()}, \"out\": \{out.length()}}",
      )
    }
    _ => {
      eprintln("{\"error\": \"usage: xcel resave <in> <out>\"}")
      @env.exit(1)
    }
  }
}
