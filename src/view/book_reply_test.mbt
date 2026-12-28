///|
test "BookReply: 同じ値に読み、欠けた欄と形の違う欄は失敗にする" {
  let book : @view.BookReply = {
    file: "b.xlsx",
    path: Some("/w/b.xlsx"),
    sheets: [{ name: "S", hidden: false, }, { name: "T", hidden: true, }],
    circular: [],
    active: Some("T"),
    version: 3,
    saved_version: 2,
    agent_writes: 1,
    date1904: false,
    today: 46024,
    can_format: true,
    build: Some("0123456789abcdef"),
  }
  let cases : Array[@view.BookReply] = [
    book,
    // --demo はパスが無く、選ばれていたシートが消されていれば active も無い
    { ..book, path: None, active: None, date1904: true, can_format: false, },
    // 印を名乗らない前の版のサーバーは build の欄を書かない
    { ..book, build: None, },
  ]
  for c in cases {
    assert_eq(@view.BookReply::of_json(c.to_json()), Ok(c))
  }
  let change = (key : String, v : Json?) => {
    guard book.to_json() is Object(o) else { return Json::null() }
    let o = o.copy()
    match v {
      Some(j) => o[key] = j
      None => o.remove(key)
    }
    Json::object(o)
  }
  // (行, 返事)
  let bad : Array[(String, Json)] = [
    ("today が無い", change("today", None)),
    ("can_format が無い", change("can_format", None)),
    ("path が無い", change("path", None)),
    ("version が文字", change("version", Some("3"))),
    ("シートに hidden が無い", change("sheets", Some([{ "name": "S" }]))),
    ("circular が無い", change("circular", None)),
    ("sheets が無い", change("sheets", None)),
    ("build が数", change("build", Some(1))),
  ]
  for c in bad {
    assert_true(@view.BookReply::of_json(c.1) is Err(_), msg=c.0)
  }
}

///|
test "SaveReply と SavedEvent: 同じ値に読み、版の食い違う保存の返事は失敗にする" {
  let save : @view.SaveReply = {
    saved: "/w/b.xlsx",
    version: 4,
    full_calc_on_load: true,
  }
  assert_eq(@view.SaveReply::of_json(save.to_json()), Ok(save))
  // 返事の形（CLI の xcel save もこのまま出す）
  assert_eq(
    save.to_json().stringify(),
    "{\"saved\":\"/w/b.xlsx\",\"version\":4,\"saved_version\":4,\"full_calc_on_load\":true}",
  )
  let skewed : Json = {
    "saved": "/w/b.xlsx",
    "version": 4,
    "saved_version": 3,
    "full_calc_on_load": false,
  }
  assert_true(@view.SaveReply::of_json(skewed) is Err(_))
  let saved : @view.SavedEvent = { version: 5, saved_version: 4, }
  assert_eq(@view.SavedEvent::of_json(saved.to_json()), Ok(saved))
  assert_true(@view.SavedEvent::of_json({ "version": 5 }) is Err(_))
}

///|
test "RenameReply と RenamedEvent: 同じ値に読み、欠けた欄は失敗にする" {
  let reply : @view.RenameReply = {
    path: "/w/c.xlsx",
    file: "c.xlsx",
    moved: [
      ("/w/b.xlsx", "/w/c.xlsx"),
      ("/w/b.xlsx.xcel.json", "/w/c.xlsx.xcel.json"),
    ],
    warning: None,
  }
  assert_eq(@view.RenameReply::of_json(reply.to_json()), Ok(reply))
  let warned = { ..reply, warning: Some("記録を書き直せない"), }
  assert_eq(@view.RenameReply::of_json(warned.to_json()), Ok(warned))
  let event : @view.RenamedEvent = { path: "/w/c.xlsx", file: "c.xlsx", }
  assert_eq(@view.RenamedEvent::of_json(event.to_json()), Ok(event))
  let bad : Array[(String, Json)] = [
    ("path が無い", { "file": "c.xlsx", "moved": [] }),
    ("file が無い", { "path": "/w/c.xlsx", "moved": [] }),
    // 返事は moved を持つ（event の data は返事として読まない）
    ("moved が無い", { "path": "/w/c.xlsx", "file": "c.xlsx" }),
    (
      "moved が配列でない",
      { "path": "/w/c.xlsx", "file": "c.xlsx", "moved": "x" },
    ),
    (
      "moved の to が無い",
      {
        "path": "/w/c.xlsx",
        "file": "c.xlsx",
        "moved": [{ "from": "/w/b.xlsx" }],
      },
    ),
    (
      "warning が文字でない",
      { "path": "/w/c.xlsx", "file": "c.xlsx", "moved": [], "warning": 1 },
    ),
    ("オブジェクトでない", Json::string("x")),
  ]
  for c in bad {
    assert_true(@view.RenameReply::of_json(c.1) is Err(_), msg=c.0)
  }
  assert_true(@view.RenamedEvent::of_json({ "path": "/w/c.xlsx" }) is Err(_))
}
