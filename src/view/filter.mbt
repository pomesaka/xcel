///|
/// オートフィルターの JSON。`xcel read` のシートの filter、POST /api/autofilter の本文と返事が同じ形を通す。
///
/// ```json
/// {"range": "A1:D20", "columns": [
///   {"col": "B", "values": ["東", "西"], "blank": false},
///   {"col": "C", "custom": {"all": true, "conds": [{"op": "greaterThanOrEqual", "value": "10"}]}},
///   {"col": "D", "kept": true}
/// ]}
/// ```
///
/// col は列の名前（範囲の中）。条件は values（と blank）、custom、kept のどれか 1 つ。
/// kept は xcel が解釈しない条件（上位 10、日付のまとまり、色など）で、読む形にだけ出る。書く形で kept を受けるのは、
/// 元に戻す（rows と一緒に送る）ときだけ。返事の before は、条件の XML を xml に入れて運ぶ（外した後にも戻せるように）。
/// xml の無い kept は、今のフィルターの同じ列の条件を写す。

///|
/// with_xml なら、kept の列に条件の XML（xml）を入れる（返事の before。元に戻すのに運ぶ）。
pub fn filter_to_json(f : @core.AutoFilter, with_xml~ : Bool = false) -> Json {
  let columns = f.columns.map(c => {
    let o : Map[String, Json] = {
      "col": Json::string(@core.col_to_letters(f.range.start.col + c.col)),
    }
    match c.criterion {
      Values(values~, blank~) => {
        o["values"] = Json::array(values.map(v => Json::string(v)))
        o["blank"] = Json::boolean(blank)
      }
      Custom(all~, conds~) =>
        o["custom"] = Json::object({
          "all": Json::boolean(all),
          "conds": Json::array(
            conds.map(c => {
              Json::object({
                "op": Json::string(c.op.name()),
                "value": Json::string(c.value),
              })
            }),
          ),
        })
      Kept(xml) => {
        o["kept"] = Json::boolean(true)
        if with_xml {
          o["xml"] = Json::string(xml)
        }
      }
    }
    Json::object(o)
  })
  Json::object({
    "range": Json::string(f.range.to_a1()),
    "columns": Json::array(columns),
  })
}

///|
/// 書く形の filter を読む。null はフィルターを外す。kept の列は、allow_kept のときだけ受け、current（今のフィルター）の
/// 同じ列の解釈しない条件をそのまま使う。
pub fn parse_filter(
  j : Json,
  current : @core.AutoFilter?,
  allow_kept~ : Bool,
) -> Result[@core.AutoFilter?, String] {
  if j is Null {
    return Ok(None)
  }
  guard j is Object(o) else {
    return Err("filter は {\"range\", \"columns\"} か null で書く")
  }
  guard o.get("range") is Some(String(text)) &&
    @core.Range::parse(text) is Some(range) &&
    range.start.row <= range.end.row &&
    range.start.col <= range.end.col else {
    return Err("filter.range に範囲（A1:D20 の形）を書く")
  }
  let items = match o.get("columns") {
    None => []
    Some(Array(a)) => a
    Some(_) => return Err("filter.columns は配列で書く")
  }
  let columns : Array[@core.FilterColumn] = []
  for item in items {
    guard item is Object(c) else {
      return Err("filter.columns の要素はオブジェクトで書く")
    }
    guard c.get("col") is Some(String(name)) &&
      @core.letters_to_col(name.to_upper()) is Some(abs) else {
      return Err(
        "filter.columns の col に列の名前（B の形）を書く",
      )
    }
    guard abs >= range.start.col && abs <= range.end.col else {
      return Err("列 \{name} は filter.range \{text} の外")
    }
    let col = abs - range.start.col
    if columns.iter().any(x => x.col == col) {
      return Err("列 \{name} の条件が 2 つある")
    }
    let kinds = ["values", "custom", "kept"].filter(k => c.contains(k))
    guard kinds.length() == 1 else {
      return Err(
        "列 \{name} には values、custom、kept のどれか 1 つを書く",
      )
    }
    let criterion = match kinds[0] {
      "values" => {
        guard c.get("values") is Some(Array(vs)) &&
          vs.iter().all(v => v is String(_)) else {
          return Err("列 \{name} の values は文字の配列で書く")
        }
        let blank = match c.get("blank") {
          None | Some(False) => false
          Some(True) => true
          Some(_) => return Err("列 \{name} の blank は真偽値で書く")
        }
        let values = vs.filter_map(v => {
          if v is String(s) {
            Some(s)
          } else {
            None
          }
        })
        if values.is_empty() && !blank {
          return Err(
            "列 \{name} の values が空で blank も偽だと、どの行も見えない",
          )
        }
        @core.FilterCriterion::Values(values~, blank~)
      }
      "custom" => {
        guard c.get("custom") is Some(Object(cu)) &&
          cu.get("conds") is Some(Array(cs)) else {
          return Err(
            "列 \{name} の custom は {\"all\", \"conds\"} で書く",
          )
        }
        let all = match cu.get("all") {
          None | Some(False) => false
          Some(True) => true
          Some(_) =>
            return Err("列 \{name} の custom.all は真偽値で書く")
        }
        guard cs.length() is (1 | 2) else {
          return Err("列 \{name} の custom.conds は 1 つか 2 つ書く")
        }
        let conds : Array[@core.FilterCond] = []
        for x in cs {
          guard x is Object(xo) &&
            xo.get("op") is Some(String(op_name)) &&
            xo.get("value") is Some(String(value)) else {
            return Err(
              "列 \{name} の custom.conds の要素は {\"op\", \"value\": 文字} で書く",
            )
          }
          guard @core.CmpOp::parse(op_name) is Some(op) else {
            return Err(
              "列 \{name} の op \{op_name} を知らない（\{@core.cmp_ops.map(o => o.name()).join("、")}）",
            )
          }
          conds.push({ op, value, })
        }
        Custom(all~, conds~)
      }
      _ => {
        guard allow_kept else {
          return Err(
            "列 \{name} の kept は元に戻すとき（rows と一緒）だけ書ける",
          )
        }
        match c.get("xml") {
          Some(String(xml)) => {
            // 保存で <filterColumn> の子にそのまま書くので、XML の断片として読めるものだけを受ける
            guard (Some(@xml.parse("<w>" + xml + "</w>")) catch { _ => None })
              is Some(_) else {
              return Err("列 \{name} の xml が XML として読めない")
            }
            @core.FilterCriterion::Kept(xml)
          }
          Some(_) => return Err("列 \{name} の xml は文字で書く")
          None => {
            let same = current.bind(cur => {
              cur.columns
              .iter()
              .find_first(x => {
                x.criterion is Kept(_) && cur.range.start.col + x.col == abs
              })
            })
            guard same is Some(k) else {
              return Err(
                "列 \{name} は、今のフィルターで解釈しない条件の列ではない",
              )
            }
            k.criterion
          }
        }
      }
    }
    columns.push({ col, criterion, })
  }
  columns.sort_by((a, b) => a.col.compare(b.col))
  Ok(Some({ range, columns, }))
}

///|
/// POST /api/autofilter の本文。`{"sheet", "filter": filter | null, "rows"?: [{"at", "count", "hidden"}], "expect"?: filter | null, "base"?}`。
/// rows を書けば条件を当てずに、その隠れを置く（返事の before を送り直して元に戻す）。
/// expect は、送る側が読んだ今のフィルター（filter の形。null は「フィルターが無い」）。サーバーの今のフィルターと違えば断る。
/// 1 つの列だけを直して送ると、読んだ後にほかで変わった列の条件を上書きするため（POST /api/set の expect と同じ考え方）。
/// 省けば比べない。
#derive(Eq, Debug)
pub(all) struct AutoFilterBody {
  sheet : String
  filter : @core.AutoFilter?
  /// (最初の行, 最後の行, 隠すか)。行は 0 から数える
  rows : Array[(Int32, Int32, Bool)]?
  /// None は比べない。Some(None) は「フィルターが無い」のはず
  expect : @core.AutoFilter??
  base : Int32?
}

///|
/// 本文を読む。current はシートの名前から今のフィルター（kept の列を写すのに使う）。
pub fn parse_autofilter_body(
  j : Json,
  current : (String) -> @core.AutoFilter?,
) -> Result[AutoFilterBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard o.get("filter") is Some(fj) else {
    return Err("filter にフィルターか null（外す）を書く")
  }
  let rows = match o.get("rows") {
    None | Some(Null) => None
    Some(rj) =>
      match rows_of_json(rj) {
        Ok(r) => {
          let total = r.fold(init=0, (n, x) => n + x.1 - x.0 + 1)
          guard total <= line_limit else {
            return Err("rows は合わせて \{line_limit} 行まで")
          }
          Some(r)
        }
        Err(m) => return Err(m)
      }
  }
  let filter = match
    parse_filter(fj, current(sheet), allow_kept=rows is Some(_)) {
    Ok(f) => f
    Err(m) => return Err(m)
  }
  // 画面は解釈しない条件の列を xml 無しで持つので、kept の列を受け、今のフィルターから写す
  let expect = match o.get("expect") {
    None => None
    Some(ej) =>
      match parse_filter(ej, current(sheet), allow_kept=true) {
        Ok(f) => Some(f)
        Err(m) => return Err("expect: " + m)
      }
  }
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  Ok({ sheet, filter, rows, expect, base, })
}

///|
/// 本文の JSON。CLI が送る形。
pub fn AutoFilterBody::to_json(self : AutoFilterBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "filter": match self.filter {
      Some(f) => filter_to_json(f)
      None => Json::null()
    },
  }
  if self.rows is Some(rows) {
    o["rows"] = rows_json(rows)
  }
  if self.expect is Some(e) {
    o["expect"] = match e {
      Some(f) => filter_to_json(f, with_xml=true)
      None => Json::null()
    }
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// rows_json の逆。範囲がシートの外に出れば Err。本文の行の数の上限は parse_autofilter_body が見る
/// （サーバーが返す返事は、上限を超えた行の隠れも持つ）。
pub fn rows_of_json(j : Json) -> Result[Array[(Int32, Int32, Bool)], String] {
  guard j is Array(items) else { return Err("rows は配列で書く") }
  let out = []
  for item in items {
    guard item is Object(r) &&
      int_field(r, "at") is Some(at) &&
      int_field(r, "count") is Some(count) &&
      count >= 1 &&
      r.get("hidden") is Some(True | False as h) else {
      return Err(
        "rows の要素は {\"at\": 0 以上, \"count\": 1 以上, \"hidden\": 真偽値} で書く",
      )
    }
    guard at.to_int64() + count.to_int64() <= @core.MAX_ROWS.to_int64() else {
      return Err("rows の範囲がシートの外に出る")
    }
    out.push((at, at + count - 1, h is True))
  }
  Ok(out)
}

///|
/// (最初, 最後, 隠すか) の並びの JSON（`[{"at", "count", "hidden"}]`）。
pub fn rows_json(rows : Array[(Int32, Int32, Bool)]) -> Json {
  Json::array(
    rows.map(r => {
      Json::object({
        "at": Json::number(r.0.to_double()),
        "count": Json::number((r.1 - r.0 + 1).to_double()),
        "hidden": Json::boolean(r.2),
      })
    }),
  )
}
