///|
test "api_url: 口のメソッドで送るなら、Route::url の URL" {
  for r in @view.routes {
    assert_eq(api_url(r, r.verb(), [("name", "S")]), r.url([("name", "S")]))
  }
}

///|
test "panic api_url: GET の口を POST で送ろうとしたら abort" {
  api_url(@view.Route::Book, Post, []) |> ignore
}

///|
test "panic api_url: POST の口を GET で送ろうとしたら abort" {
  api_url(@view.Route::Read, Get, []) |> ignore
}
