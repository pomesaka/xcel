// covers: src/drawing/**, src/xlsx/drawing_read.mbt, src/xlsx/part.mbt, src/xlsx/facts.mbt, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/main.mbt, cmd/xcel/command.mbt, cmd/xcel-serve/read.mbt
// 壊しにいく流れ。start.sh で noalt.xlsx を開き直した直後に流す。最後にサーバーを止める（PID は work/srv.pid）。
// 挿入の undo の後、図の行を消した後、保存して止めた後のファイルの答え、別のフォルダからの絶対パス、同じ問いの 2 回め。
import { join } from 'node:path'
import { PORT, WORK, V, canon, check, done, eq, http, xcel } from './lib'
import { drawObjects as allObjects } from './expected'

const drawObjects = (...a: number[]) => allObjects(...a).filter(o => o.id !== 15)
const objs = (r: any) => r.json?.sheets?.[0]?.objects

// a. 挿入を undo で戻す
const ins = xcel(['insert-rows', 'srv.xlsx', '--sheet', 'Draw', '5', '2'], PORT)
eq('insert-rows: 0', ins.code, 0)
const und = await http(PORT, '/api/rows/delete', ins.json?.undo)
eq('undo（/api/rows/delete）: 200', und.status, 200)
eq('undo の後: アンカーが元に戻る', objs(xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)), drawObjects())

// b. 同じ問いを 2 回: 同じ答え（覚えた部品から作り直しても変わらない）
const q1 = xcel(['drawing', 'srv.xlsx'], PORT).out
const q2 = xcel(['drawing', 'srv.xlsx'], PORT).out
eq('同じ問いの 2 回め: 同じ文字', q1 === q2, true)

// c. 図の左上の行（2 行目。Box A と Box B と Picture 1 の行）を消す
const del = xcel(['delete-rows', 'srv.xlsx', '--sheet', 'Draw', '2'], PORT)
console.log('  delete-rows 2:', del.code, (del.code === 0 ? del.out : del.err).trim().slice(0, 300))
const afterDel = xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('delete-rows の後: drawing は 0', afterDel.code, 0)
for (const o of objs(afterDel) ?? []) console.log(`  id ${o.id} anchor ${JSON.stringify(o.anchor)} box ${JSON.stringify(o.box)}`)

// d. 別のフォルダから絶対パスで
const abs = xcel(['drawing', join(WORK, 'srv.xlsx'), '--sheet', 'Draw'], PORT, V)
eq('別のフォルダから絶対パス: source server、同じ答え', [abs.json?.source, canon(objs(abs)) === canon(objs(afterDel))], ['server', true])

// e. 保存してサーバーを止め、ファイルを読む答えと比べる
const sv = xcel(['save', 'srv.xlsx'], PORT)
eq('save: 0', sv.code, 0)
const serverAnswer = objs(afterDel)
const pid = (await Bun.file(join(WORK, 'srv.pid')).text()).trim()
process.kill(Number(pid))
await Bun.sleep(500)
const file = xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('止めた後: source file', file.json?.source, 'file')
check('保存したファイルの答え = サーバーの答え', canon(objs(file)) === canon(serverAnswer),
  { file: objs(file)?.map((o: any) => [o.id, o.anchor]), server: serverAnswer?.map((o: any) => [o.id, o.anchor]) })
done()
