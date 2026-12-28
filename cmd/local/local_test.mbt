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
async test "register_server: ポートの名前の記録に PID とブックを書き、running_servers_in が読み、消すと読まない" {
  for book in [Some("/w/a.xlsx"), None] {
    let dir = @fs.tmpdir(prefix="xcel-servers") + "/servers"
    let path = @local.register_server(dir, 4871, book)
    assert_eq(@local.running_servers_in(dir, @local.pid_alive), [
      { port: 4871, pid: @local.own_pid(), book, },
    ])
    @fs.remove(path)
    assert_eq(@local.running_servers_in(dir, @local.pid_alive), [])
    @fs.remove(dir[:dir.rev_find("/").unwrap()], recursive=true)
  }
}

///|
async test "running_servers_in: 生きている PID の記録だけを、ポートの順に返す。前の版の PID だけの記録は book を None で読む" {
  let dir = @fs.tmpdir(prefix="xcel-servers")
  // (ファイルの名前, 中身)
  let files : Array[(String, String)] = [
    ("4873", "200\n"), // 前の版の、PID だけの記録
    ("4871", "100\n"),
    ("4875", "300\n"), // 止まったサーバーの残った記録
    ("4877", "壊れた中身"),
    ("notes.txt", "100\n"),
    ("4881", "{\"pid\": 100, \"book\": \"/w/a.xlsx\"}\n"),
    ("4883", "{\"pid\": 200}\n"), // --demo
    ("4885", "{\"pid\": 300, \"book\": \"/w/a.xlsx\"}\n"), // kill -9 で残った記録
    ("4887", "{\"book\": \"/w/a.xlsx\"}"),
    ("4889", "{\"pid\": \"100\"}"),
    ("4891", "{\"pid\": 100, \"book\": 1}"),
  ]
  for f in files {
    @fs.write_text(dir + "/" + f.0, f.1)
  }
  let alive = (pid : Int32) => pid == 100 || pid == 200
  assert_eq(@local.running_servers_in(dir, alive), [
    { port: 4871, pid: 100, book: None, },
    { port: 4873, pid: 200, book: None, },
    { port: 4881, pid: 100, book: Some("/w/a.xlsx"), },
    { port: 4883, pid: 200, book: None, },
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

///|
test "lookup_server: 記録の book が渡したブックと同じものを探し、1 つなら Found、2 つ以上なら Duplicated、無ければ全部を Missing に入れる" {
  let a1 : @local.RunningServer = {
    port: 4848,
    pid: 1,
    book: Some("/w/a.xlsx"),
  }
  let b : @local.RunningServer = {
    port: 4849,
    pid: 2,
    book: Some("/w/b.xlsx"),
  }
  let a2 : @local.RunningServer = {
    port: 4850,
    pid: 3,
    book: Some("/w/a.xlsx"),
  }
  let demo : @local.RunningServer = { port: 4851, pid: 4, book: None, }
  // (説明, 記録, 探すブック, 期待)
  let cases : Array[
    (String, Array[@local.RunningServer], String, @local.ServerLookup),
  ] = [
    ("1 つだけ合う", [a1, b, demo], "/w/b.xlsx", Found(b)),
    ("2 つが合う", [a1, b, a2], "/w/a.xlsx", Duplicated([a1, a2])),
    ("合わない", [a1, b, demo], "/w/c.xlsx", Missing([a1, b, demo])),
    ("記録が無い", [], "/w/a.xlsx", Missing([])),
    // book の無い記録（--demo と前の版）は、どのブックとも合わない
    ("book の無い記録だけ", [demo], "/w/a.xlsx", Missing([demo])),
  ]
  for c in cases {
    assert_eq(@local.lookup_server(c.1, c.2), c.3, msg=c.0)
  }
}

///|
test "parse_port: 付いていなければ None、1 から 65535 の整数なら Some、ほかは断る" {
  // (XCEL_PORT の値, 期待。Err は断ること)
  let cases : Array[(String?, Result[Int32?, Unit])] = [
    (None, Ok(None)),
    (Some("4871"), Ok(Some(4871))),
    (Some("1"), Ok(Some(1))),
    (Some("65535"), Ok(Some(65535))),
    (Some(""), Err(())),
    (Some("abc"), Err(())),
    (Some("0"), Err(())),
    (Some("70000"), Err(())),
    (Some("-1"), Err(())),
  ]
  for c in cases {
    let got = @local.parse_port(c.0).map_err(_ => ())
    assert_eq(got, c.1, msg=c.0.unwrap_or("(無し)"))
  }
}

///|
test "stale_shot_dirs: shot-<PID> の形で、PID が自分でなく生きていないものだけを選ぶ" {
  // 100 は生きている、7 は自分
  let alive = (pid : Int32) => pid == 100 || pid == 7
  // (説明, 名前, 選ぶか)
  let cases : Array[(String, String, Bool)] = [
    ("生きていない PID", "shot-42", true),
    ("生きている PID", "shot-100", false),
    ("自分の PID", "shot-7", false),
    ("頭が違う", "xshot-42", false),
    ("数でない", "shot-abc", false),
    ("shot_profile_dir が作らない綴り", "shot-042", false),
    ("0 以下", "shot--3", false),
  ]
  for c in cases {
    assert_eq(@local.stale_shot_dirs([c.1], alive, 7) == [c.1], c.2, msg=c.0)
  }
  // 自分の PID は、生きていないと言われても選ばない
  assert_eq(@local.stale_shot_dirs(["shot-7"], _ => false, 7), [])
  // 渡した順のまま返す
  assert_eq(@local.stale_shot_dirs(["shot-43", "shot-42"], alive, 7), [
    "shot-43", "shot-42",
  ])
}

///|
test "book_lock_path: 同じパスは同じ名前、違うパスは違う名前で、長いパスも名前の長さは変わらない" {
  let long = "/w/" + "あ".repeat(400) + ".xlsx"
  let a = @local.book_lock_path("/l", "/w/a.xlsx")
  assert_eq(a, @local.book_lock_path("/l", "/w/a.xlsx"))
  assert_true(a != @local.book_lock_path("/l", "/w/b.xlsx"))
  assert_true(a.has_prefix("/l/") && a.has_suffix(".lock"))
  assert_eq(@local.book_lock_path("/l", long).length(), a.length())
}

///|
async test "hold_book: 1 つのブックのロックは 1 つだけが取れ、放すと次が取れる。違うブックは別に取れる" {
  let dir = @fs.tmpdir(prefix="xcel-book-lock")
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let first = @local.hold_book(dir, "/w/a.xlsx")
  assert_true(first is Some(_))
  assert_true(@local.hold_book(dir, "/w/a.xlsx") is None)
  let other = @local.hold_book(dir, "/w/b.xlsx")
  assert_true(other is Some(_))
  if first is Some(f) {
    f.close()
  }
  // 同じパッケージのほかのテストが並んで子のプロセスを起動すると、fork から exec までの間は子もロックの fd を
  // 持つ（O_CLOEXEC は exec で閉じる）ので、少し待って取り直す。xcel-serve はプロセスを起動しないので、こうならない
  let mut again = None
  for _ in 0..<50 {
    again = @local.hold_book(dir, "/w/a.xlsx")
    if again is Some(_) {
      break
    }
    @async.sleep(10)
  }
  assert_true(again is Some(_))
  for f in [again, other] {
    if f is Some(f) {
      f.close()
    }
  }
}

///|
test "paired_server_exe: moon のビルドの置き場は同じビルドの xcel-serve.exe、ほかは同じフォルダの xcel-serve" {
  // (CLI の実行ファイル, 組の xcel-serve)
  let cases : Array[(String, String)] = [
    (
      "/w/_build/native/release/build/cmd/xcel/xcel.exe", "/w/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe",
    ),
    (
      "/w/_build/native/debug/build/cmd/xcel/xcel.exe", "/w/_build/native/debug/build/cmd/xcel-serve/xcel-serve.exe",
    ),
    ("/h/.local/share/xcel/xcel", "/h/.local/share/xcel/xcel-serve"),
    ("/h/bin/xcel.exe", "/h/bin/xcel-serve"),
  ]
  for c in cases {
    assert_eq(@local.paired_server_exe(c.0), c.1, msg=c.0)
  }
}

///|
async test "file_build: 中身の FNV-1a を 16 桁の 16 進で返し、symlink は先の中身、読めなければ None" {
  let dir = @fs.tmpdir(prefix="xcel-build")
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  @fs.write_text(dir + "/empty", "")
  @fs.write_text(dir + "/a", "a")
  @fs.write_text(dir + "/b", "b")
  sh("ln -s '\{dir}/a' '\{dir}/link'") |> ignore
  // (名前, パス, 印)
  let cases : Array[(String, String, String?)] = [
    ("空", dir + "/empty", Some("cbf29ce484222325")),
    ("a", dir + "/a", Some("af63dc4c8601ec8c")),
    ("symlink は先の中身", dir + "/link", Some("af63dc4c8601ec8c")),
    ("無い", dir + "/none", None),
  ]
  for c in cases {
    assert_eq(@local.file_build(c.1), c.2, msg=c.0)
  }
  assert_true(
    @local.file_build(dir + "/b") != @local.file_build(dir + "/a"),
    msg="中身が違えば印も違う",
  )
}
