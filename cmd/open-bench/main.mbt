///|
/// 手元の計測。xcel-serve が開くときと同じ順（xlsx を読む、Calc::new、recalc_missing）を n 回くり返し、
/// 段ごとの時間の中央値をミリ秒で出す。取引先のブックを使うので、値や名前は出さない。
/// くり返すので、`sample` などのプロファイラを当てて、どこで時間を使うかも見られる。
///
/// `moon run cmd/open-bench --target native --release -- <xlsx> [n]`
async fn main {
  let args = @env.args()
  guard args.length() >= 2 else {
    println("usage: open-bench <xlsx> [n]")
    @env.exit(2)
  }
  let n = if args.length() >= 3 {
    @string.parse_int(args[2]) catch {
      _ => 5
    }
  } else {
    5
  }
  let bytes = @fs.read_binary(args[1])
  let t_open : Array[Double] = []
  let t_new : Array[Double] = []
  let t_missing : Array[Double] = []
  for _ in 0..<n {
    let t0 = @bench.monotonic_clock_start()
    let book = @xlsx.Book::open(bytes) catch {
      e => {
        println("読めない: \{e}")
        @env.exit(1)
      }
    }
    t_open.push(@bench.monotonic_clock_end(t0) / 1000.0)
    let t1 = @bench.monotonic_clock_start()
    let calc = @calc.Calc::new(book.workbook, today=46357)
    t_new.push(@bench.monotonic_clock_end(t1) / 1000.0)
    let t2 = @bench.monotonic_clock_start()
    calc.recalc_missing() |> ignore
    t_missing.push(@bench.monotonic_clock_end(t2) / 1000.0)
  }
  println(
    "{\"n\": \{n}, \"open_ms\": \{median(t_open)}, \"calc_new_ms\": \{median(t_new)}, \"recalc_missing_ms\": \{median(t_missing)}}",
  )
}

///|
fn median(xs : Array[Double]) -> Double {
  xs.sort()
  xs[xs.length() / 2]
}
