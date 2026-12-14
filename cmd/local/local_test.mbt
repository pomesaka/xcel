///|
test "absolute_path" {
  let cases : Array[(String, String, String)] = [
    ("/w", "book.xlsx", "/w/book.xlsx"),
    ("/w", "./a/../book.xlsx", "/w/book.xlsx"),
    ("/w/x", "../book.xlsx", "/w/book.xlsx"),
    ("/w", "/abs//dir/./b.xlsx", "/abs/dir/b.xlsx"),
    ("/", "../../b.xlsx", "/b.xlsx"),
  ]
  for c in cases {
    assert_eq(@local.absolute_path(c.0, c.1), c.2, msg="\{c.0} \{c.1}")
  }
}

///|
test "pid_alive: 動いているプロセスだけを生きているとし、0 以下は数えない" {
  // (説明, PID, 期待)
  let cases : Array[(String, Int32, Bool)] = [
    ("このプロセス", @local.own_pid(), true),
    ("無い番号", 99999999, false),
    // kill(0, 0) はプロセスグループを指すので、0 と負の数は生きているとしない
    ("0", 0, false),
    ("負の数", -1, false),
  ]
  for c in cases {
    assert_eq(@local.pid_alive(c.1), c.2, msg=c.0)
  }
}

///|
async test "register_server: ポートの名前の記録を書き、running_servers_in が読み、消すと読まない" {
  let dir = @fs.tmpdir(prefix="xcel-servers") + "/servers"
  let path = @local.register_server(dir, 4871)
  assert_eq(@local.running_servers_in(dir, @local.pid_alive), [
    { port: 4871, pid: @local.own_pid(), },
  ])
  @fs.remove(path)
  assert_eq(@local.running_servers_in(dir, @local.pid_alive), [])
  @fs.remove(dir[:dir.rev_find("/").unwrap()], recursive=true)
}

///|
async test "running_servers_in: 生きている PID の記録だけを、ポートの順に返す" {
  let dir = @fs.tmpdir(prefix="xcel-servers")
  // (ファイルの名前, 中身)
  let files : Array[(String, String)] = [
    ("4873", "200\n"),
    ("4871", "100\n"),
    ("4875", "300\n"), // 止まったサーバーの残った記録
    ("4877", "壊れた中身"),
    ("notes.txt", "100\n"),
  ]
  for f in files {
    @fs.write_text(dir + "/" + f.0, f.1)
  }
  let alive = (pid : Int32) => pid == 100 || pid == 200
  assert_eq(@local.running_servers_in(dir, alive), [
    { port: 4871, pid: 100, },
    { port: 4873, pid: 200, },
  ])
  assert_eq(@local.running_servers_in(dir + "/none", alive), [])
  @fs.remove(dir, recursive=true)
}

///|
async fn sh(script : String) -> String {
  @process.run("/bin/sh", ["-c", script], stdout=Collect)
  .stdout_text()
  .trim()
  .to_owned()
}

///|
async test "process_stale: 起動した後に、起動したパスのファイルが rename で置き換わったプロセスだけを古いとする" {
  let dir = @fs.tmpdir(prefix="xcel-stale")
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let exe = dir + "/sleeper"
  // /bin/sleep を写すと、macOS は署名の合わない写しを SIGKILL で止めるので、小さな実行ファイルを作る
  let src = dir + "/sleeper.c"
  @fs.write_text(
    src, "#include <unistd.h>\nint main(void) { sleep(30); return 0; }\n",
  )
  sh("cc -o '\{exe}' '\{src}' && cp '\{exe}' '\{exe}.orig'") |> ignore
  // 子は sh の背景で動かし、PID を控えて、最後にその PID だけを止める
  let pid = @string.parse_int(sh("'\{exe}' 30 >/dev/null 2>&1 & echo $!"))
  defer @async.protect_from_cancel(() => sh("kill \{pid}") |> ignore)
  // 起動の時刻とファイルの更新の時刻の差を、ファイルの時刻の細かさより大きくする
  @async.sleep(1100)
  assert_eq(@local.process_stale(pid), Some(false), msg="置き換える前")
  // install.sh と同じく、別の名前に写してから rename で置き換える
  sh("cp '\{exe}.orig' '\{exe}.new' && mv -f '\{exe}.new' '\{exe}'") |> ignore
  assert_eq(@local.process_stale(pid), Some(true), msg="置き換えた後")
  assert_eq(
    @local.process_stale(@local.own_pid()),
    Some(false),
    msg="このテスト",
  )
  assert_eq(@local.process_stale(0), None, msg="プロセスが無い")
}
