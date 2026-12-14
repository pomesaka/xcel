///|
test "cookie_value: 名前の合う cookie の値だけを読む" {
  let cases : Array[(String, String?)] = [
    ("xcel-4848=abc", Some("abc")),
    ("a=1; xcel-4848=abc; b=2", Some("abc")),
    ("xcel-48480=zzz; xcel-4848=abc", Some("abc")),
    ("a=1", None),
    ("", None),
  ]
  for c in cases {
    assert_eq(cookie_value(c.0, "xcel-4848"), c.1, msg=c.0)
  }
}

///|
test "files_set_cookie: 画面のスクリプトから読めず、ほかのサイトからは付かず、/files/ にだけ送る cookie" {
  assert_eq(
    files_set_cookie(4848, "t"),
    "xcel-4848=t; HttpOnly; SameSite=Strict; Path=/files/",
  )
}

///|
async test "book_file: ブックのフォルダの下の .md と .html だけを出し、外へ出る symlink と開けないファイルは断る" {
  let root = "_build/book_file_test"
  @fs.remove(root, recursive=true, allow_missing=true)
  defer @fs.remove(root, recursive=true, allow_missing=true)
  let dir = "\{root}/book"
  @fs.mkdir("\{dir}/notes", recursive=true)
  let put = async fn(path : String, body : String) {
    let f = @fs.create(path)
    defer f.close()
    f.write(@utf8.encode(body))
  }
  put("\{dir}/notes/a.md", "# a")
  put("\{dir}/page.html", "<p>x</p>")
  put("\{dir}/secret.env", "KEY=1")
  put("\{root}/up.md", "up")
  let link = async fn(target : String, name : String) {
    let r = @process.run("ln", ["-s", target, name], stdout=Collect)
    assert_eq(r.exit_code, 0)
  }
  // フォルダの外のファイルと、中の開けないファイルを指す symlink
  link("../up.md", "\{dir}/out.md")
  link("secret.env", "\{dir}/env.md")
  link("notes/a.md", "\{dir}/in.md")
  // 実際の名前の %xx は戻さずに確かめる（x%2emd は拡張子が .md でない）
  put("\{dir}/x%2emd", "<script>x</script>")
  link("x%2emd", "\{dir}/y.md")
  // 名前に % と + を含むファイルも開ける
  put("\{dir}/100%.md", "pct")
  put("\{dir}/C++.md", "plus")
  let ok = async fn(raw : String) -> (String, String, Bool) {
    match book_file(dir, raw) {
      Ok((b, t, s)) => (@utf8.decode(b), t, s)
      Err((code, why)) => fail("断った \{raw}: \{code} \{why}")
    }
  }
  assert_eq(ok("notes/a.md"), ("# a", "text/plain; charset=utf-8", false))
  assert_eq(ok("page.html"), ("<p>x</p>", "text/html; charset=utf-8", true))
  assert_eq(ok("in.md"), ("# a", "text/plain; charset=utf-8", false))
  assert_eq(ok("notes/%61.md"), ("# a", "text/plain; charset=utf-8", false))
  assert_eq(ok("100%25.md"), ("pct", "text/plain; charset=utf-8", false))
  assert_eq(ok("C++.md"), ("plus", "text/plain; charset=utf-8", false))
  assert_eq(ok("C%2B%2B.md"), ("plus", "text/plain; charset=utf-8", false))
  let refused = async fn(raw : String) -> String {
    match book_file(dir, raw) {
      Ok(_) => fail("出した \{raw}")
      Err((code, why)) => {
        assert_eq(code, 404, msg=raw)
        why
      }
    }
  }
  for
    raw in ["out.md", "env.md", "y.md", "../up.md", "notes/%2e%2e/%2e%2e/up.md"] {
    assert_true(
      refused(raw).contains("ブックのフォルダの外は開けない"),
      msg=raw,
    )
  }
  assert_true(refused("secret.env").contains("開けるのは"))
  assert_true(refused("none.md").contains("が無い"))
}
