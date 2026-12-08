///|
/// 入力規則と条件付き書式の規則の足し、置き換え、削除。
/// 入力規則はシートの中の順（index）で、条件付き書式の規則は priority で指す。
/// 規則は値を変えないので、呼ぶ側は計算し直さなくてよい。

///|
/// 範囲が ranges のどれかと重なる、ほかの入力規則（skip を除く）の範囲。
fn Sheet::validation_overlap(
  self : Sheet,
  ranges : Array[Range],
  skip : Int32?,
) -> (Range, Range)? {
  for i, v in self.validations {
    if skip == Some(i) {
      continue
    }
    for a in ranges {
      for b in v.ranges {
        if a.overlaps(b) {
          return Some((a, b))
        }
      }
    }
  }
  None
}

///|
/// 入力規則を足す（index が None なら末尾）か、index の規則を置き換える。置き換えたら前の規則を返す。
/// 範囲が空か上限の外か、ほかの入力規則と重なれば断り、何も変えない。
/// Calc は規則の式を依存に持たず、評価器（Calc::validation_evaluator）が評価のたびに読むので、置いた後に Calc に知らせなくてよい。
pub fn Sheet::put_validation(
  self : Sheet,
  index : Int32?,
  v : DataValidation,
) -> Result[DataValidation?, ModelError] {
  if index is Some(i) && (i < 0 || i >= self.validations.length()) {
    return Err(NoRule(i.to_string()))
  }
  match check_ranges(v.ranges) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  if self.validation_overlap(v.ranges, index) is Some((a, b)) {
    return Err(OverlappingValidation(a, b))
  }
  match index {
    Some(i) => {
      let before = self.validations[i]
      self.validations[i] = v
      Ok(Some(before))
    }
    None => {
      self.validations.push(v)
      Ok(None)
    }
  }
}

///|
/// index の入力規則を消し、消した規則を返す。
pub fn Sheet::remove_validation(
  self : Sheet,
  index : Int32,
) -> Result[DataValidation, ModelError] {
  guard index >= 0 && index < self.validations.length() else {
    return Err(NoRule(index.to_string()))
  }
  Ok(self.validations.remove(index))
}

///|
/// 条件付き書式の 1 つの規則と、それを当てる範囲。`<conditionalFormatting>` の組をほどいた形。
#derive(Eq, Debug)
pub(all) struct CfEntry {
  ranges : Array[Range]
  rule : CfRule
}

///|
/// シートの条件付き書式の規則。priority の順（同じなら組の順）。
pub fn Sheet::cf_rules(self : Sheet) -> Array[CfEntry] {
  let out = []
  for cf in self.conditional_formats {
    for r in cf.rules {
      out.push({ ranges: cf.ranges, rule: r, })
    }
  }
  out
  .mut_view()
  .stable_sort_by((a, b) => a.rule.priority.compare(b.rule.priority))
  out
}

///|
/// priority の規則の位置（組の番号, 組の中の番号）。
fn Sheet::cf_position(self : Sheet, priority : Int32) -> (Int32, Int32)? {
  for i, cf in self.conditional_formats {
    for j, r in cf.rules {
      if r.priority == priority {
        return Some((i, j))
      }
    }
  }
  None
}

///|
/// 条件付き書式の規則を足す（at が None）か、priority が at の規則を置き換える。置き換えたら前の規則を返す。
/// entry.rule.priority が既にある規則（置き換える規則を除く）と同じなら、その番号以上の規則を 1 つずつ後ろへずらす。
/// 範囲が元の組と同じ置き換えは組の中で替え、範囲が違えば元の組から抜いて、自分の範囲の組を末尾に足す
/// （抜いて空になった組は消す）。範囲が空か上限の外か、at の規則が無ければ断り、何も変えない。
/// priority を決めるのは呼ぶ側（足すときの既定は Sheet::next_cf_priority）。
/// Calc は規則の式を依存に持たず、評価器（Calc::cf_evaluator）が評価のたびに読むので、置いた後に Calc に知らせなくてよい。
pub fn Sheet::put_cf_rule(
  self : Sheet,
  at : Int32?,
  entry : CfEntry,
) -> Result[CfEntry?, ModelError] {
  match check_ranges(entry.ranges) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let old = match at {
    Some(p) =>
      match self.cf_position(p) {
        Some(pos) => Some(pos)
        None => return Err(NoRule(p.to_string()))
      }
    None => None
  }
  let before = old.map(pos => {
    let cf = self.conditional_formats[pos.0]
    { ranges: cf.ranges, rule: cf.rules[pos.1], }
  })
  let p = entry.rule.priority
  // ずらす前に、置き換える規則の印（組と組の中の位置）を取る。ずらしで priority が変わっても位置は変わらない
  let taken = self.conditional_formats
    .iter()
    .any(cf => {
      cf.rules.iter().any(r => r.priority == p && Some(r.priority) != at)
    })
  if taken {
    for k, cf in self.conditional_formats {
      self.conditional_formats[k] = {
        ..cf,
        rules: cf.rules.mapi((j, r) => {
          if r.priority >= p && Some((k, j)) != old {
            { ..r, priority: r.priority + 1, }
          } else {
            r
          }
        }),
      }
    }
  }
  match old {
    Some((i, j)) if self.conditional_formats[i].ranges == entry.ranges => {
      let cf = self.conditional_formats[i]
      let rules = cf.rules.copy()
      rules[j] = entry.rule
      self.conditional_formats[i] = { ..cf, rules, }
    }
    Some((i, j)) => {
      self.remove_cf_at(i, j)
      self.conditional_formats.push({
        ranges: entry.ranges,
        rules: [entry.rule],
      })
    }
    None =>
      self.conditional_formats.push({
        ranges: entry.ranges,
        rules: [entry.rule],
      })
  }
  Ok(before)
}

///|
/// 組 i の j 番めの規則を抜く。空になった組は消す。
fn Sheet::remove_cf_at(self : Sheet, i : Int32, j : Int32) -> Unit {
  let cf = self.conditional_formats[i]
  if cf.rules.length() == 1 {
    self.conditional_formats.remove(i) |> ignore
  } else {
    let rules = cf.rules.copy()
    rules.remove(j) |> ignore
    self.conditional_formats[i] = { ..cf, rules, }
  }
}

///|
/// priority の条件付き書式の規則を消し、消した規則を返す。ほかの規則の priority はずらさない。
pub fn Sheet::remove_cf_rule(
  self : Sheet,
  priority : Int32,
) -> Result[CfEntry, ModelError] {
  guard self.cf_position(priority) is Some((i, j)) else {
    return Err(NoRule(priority.to_string()))
  }
  let cf = self.conditional_formats[i]
  let before = { ranges: cf.ranges, rule: cf.rules[j], }
  self.remove_cf_at(i, j)
  Ok(before)
}

///|
/// 足す規則の既定の priority。今ある最大の次（規則が無ければ 1）。
pub fn Sheet::next_cf_priority(self : Sheet) -> Int32 {
  let mut max = 0
  for cf in self.conditional_formats {
    for r in cf.rules {
      if r.priority > max {
        max = r.priority
      }
    }
  }
  max + 1
}

///|
/// 2 つ以上の規則が持つ priority（小さい順）。xlsx は priority の重なりを禁じないが、規則を priority で指して
/// 変えるには 1 つに決まらないといけない。
pub fn Sheet::duplicate_cf_priorities(self : Sheet) -> Array[Int32] {
  let seen : Set[Int32] = Set([])
  let dup : Array[Int32] = []
  for e in self.cf_rules() {
    let p = e.rule.priority
    if seen.contains(p) {
      if !dup.contains(p) {
        dup.push(p)
      }
    } else {
      seen.insert(p)
    }
  }
  dup
}
