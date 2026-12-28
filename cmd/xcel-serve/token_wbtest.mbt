///|
async test "load_token_at: 同時に作っても、どちらも置いたトークンを返す。置いてあればそれを、短ければ置き換える" {
  let dir = @fs.tmpdir(prefix="xcel-token")
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  for i in 0..<20 {
    let path = dir + "/t\{i}/token"
    let got : Array[String] = []
    @async.with_task_group(g => {
      for _ in 0..<4 {
        g.spawn_bg(async fn() { got.push(load_token_at(path)) })
      }
    })
    let saved = @fs.read_text(path)
    assert_eq(got, [saved, saved, saved, saved], msg="\{i} 回目")
    assert_eq(
      @fs.readdir(dir + "/t\{i}"),
      ["token"],
      msg="一時のファイルが残る",
    )
  }
  let path = dir + "/t0/token"
  let saved = @fs.read_text(path)
  assert_eq(load_token_at(path), saved)
  @fs.write_text(path, "short")
  let made = load_token_at(path)
  assert_true(made.length() >= 32)
  assert_eq(@fs.read_text(path), made)
}
