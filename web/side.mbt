///|
/// 格子の右（狭い幅では下から出るシート）の置き場に出すパネル。コメントとエージェントの変更は同じ置き場なので、
/// 開くのはどちらか 1 つだけ。2 つの Bool で持つと両方が開いた状態を作れるので、1 つの値で持つ。
#derive(Eq)
priv enum Side {
  Closed
  Comments
  Agent
}

///|
/// 置き場のパネルを side にする。閉じることになったパネルはここで描き直して隠す。開いた側は、呼んだ側が
/// focus の行き先を付けて描く。
fn set_side(app : App, side : Side) -> Unit {
  let was = app.side
  app.side = side
  if was == side {
    return
  }
  match was {
    Comments => render_comments(app, "")
    Agent => render_agent(app)
    Closed => ()
  }
}
