///|
/// 断った返事（4xx と 5xx）の本文 `{"error": 理由}`。サーバー（cmd/xcel-serve の error_json、Refused::to_json）と CLI の
/// 使い方の誤りは to_json で書き、画面は error_of_reply で読む。結合の口は Refused の extra で blocking を足す。
#derive(Eq, Debug)
pub(all) struct ErrorReply {
  error : String
}

///|
pub fn ErrorReply::to_json(self : ErrorReply) -> Json {
  { "error": Json::string(self.error) }
}

///|
/// 返事 reply の断りの理由。{"error": 文字} でなければ None（プロキシの HTML や、届かなかった返事）。
/// 呼ぶ側は None のとき、本文か状態の番号を出す（断られたことは失わない）。
pub fn error_of_reply(reply : Json) -> String? {
  match reply {
    Object(o) =>
      match o.get("error") {
        Some(String(e)) => Some(e)
        _ => None
      }
    _ => None
  }
}
