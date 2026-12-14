// covers: src/drawing/**, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/command.mbt, cmd/xcel/main.mbt, cmd/xcel/remote.mbt, cmd/xcel-serve/read.mbt, src/xlsx/drawing_read.mbt
// start.sh graph.xlsx で work/srv.xlsx（graph.xlsx の複製）を開いた xcel-serve に、xcel drawing --as graph を当てる。
// 行の挿入（CLI）とシートの名前の変更（HTTP）の後も答えるか、--out、既定の形を確かめる。
// 使い方: start.sh graph.xlsx の後に bun graph_server_flow.ts。サーバーの状態を変えるので、流し直すときは stop.sh と start.sh graph.xlsx から
import { mkdirSync, readdirSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { PORT, WORK, check, done, eq, http, xcel } from './lib'
import { checkNet } from './graph_expected'

// ファイルの答え（graph.xlsx はサーバーが開いた srv.xlsx と別のファイルなので、ファイルを読む）
const fileG = xcel(['drawing', 'graph.xlsx', '--as', 'graph'], PORT)
eq('ファイルの答え: source file', fileG.json?.source, 'file')

// 1. 開いた直後
const a = xcel(['drawing', 'srv.xlsx', '--as', 'graph'], PORT)
eq('server --as graph: 終了コード 0、source server', [a.code, a.json?.source], [0, 'server'])
eq('server --as graph: sheets と unplaced_media がファイルの答えと同じ',
  [a.json?.sheets, a.json?.unplaced_media], [fileG.json?.sheets, fileG.json?.unplaced_media])
const base0 = xcel(['drawing', 'srv.xlsx', '--sheet', 'Net'], PORT)
eq('server 既定: source server、sheet と objects の形', [base0.json?.source, Object.keys(base0.json?.sheets?.[0] ?? {}).sort()],
  ['server', ['objects', 'sheet']])
checkNet(eq, 'server', a.json?.sheets?.[0], base0.json?.sheets?.[0]?.objects ?? [])

// 2. 1 行目の前に 3 行を足す（全部の図の上）
const ins = xcel(['insert-rows', 'srv.xlsx', '--sheet', 'Net', '1', '3'], PORT)
eq('insert-rows: 終了コード 0', ins.code, 0)
if (ins.code !== 0) console.log('  stderr:', ins.err.trim())
const b = xcel(['drawing', 'srv.xlsx', '--as', 'graph', '--sheet', 'Net'], PORT)
eq('行の挿入の後 --as graph: 終了コード 0、source server', [b.code, b.json?.source], [0, 'server'])
const base1 = xcel(['drawing', 'srv.xlsx', '--sheet', 'Net'], PORT)
checkNet(eq, '行の挿入の後', b.json?.sheets?.[0], base1.json?.sheets?.[0]?.objects ?? [])
const rowOf = (cell: string) => Number(cell.replace(/^[A-Z]+/, ''))
const before = a.json?.sheets?.[0]?.nodes ?? []
const after = b.json?.sheets?.[0]?.nodes ?? []
eq('行の挿入の後: 根の図の anchor の from と to が 3 行下がる',
  after.filter((n: any) => n.anchor).map((n: any) => [n.id, rowOf(n.anchor.from), rowOf(n.anchor.to)]),
  before.filter((n: any) => n.anchor).map((n: any) => [n.id, rowOf(n.anchor.from) + 3, rowOf(n.anchor.to) + 3]))
eq('行の挿入の後: box は部品の値のまま', after.map((n: any) => n.box), before.map((n: any) => n.box))

// 3. シートの名前を変える
const r = await http(PORT, '/api/sheets/rename', { sheet: 'Net', name: 'Net2' })
eq('/api/sheets/rename: 200', r.status, 200)
if (r.status !== 200) console.log('  body:', JSON.stringify(r.json))
const c = xcel(['drawing', 'srv.xlsx', '--as', 'graph'], PORT)
eq('名前の変更の後: シートの名前', c.json?.sheets?.map((s: any) => s.sheet), ['Net2', 'Plain'])
eq('名前の変更の後: edges と junctions は同じ', [c.json?.sheets?.[0]?.edges, c.json?.sheets?.[0]?.junctions],
  [b.json?.sheets?.[0]?.edges, b.json?.sheets?.[0]?.junctions])
const old = xcel(['drawing', 'srv.xlsx', '--as', 'graph', '--sheet', 'Net'], PORT)
eq('名前の変更の後 --sheet Net（古い名前）: 終了コード 1、標準出力は空', [old.code, old.out], [1, ''])
console.log('  stderr:', old.err.trim())

// 4. --out（サーバーが開いていても画像はファイルから読む）
const out = join(WORK, 'gsrv-out')
rmSync(out, { recursive: true, force: true })
mkdirSync(out)
const o = xcel(['drawing', 'srv.xlsx', '--as', 'graph', '--sheet', 'Net2', '--out', 'gsrv-out'], PORT)
eq('server --as graph --out: 終了コード 0、source server', [o.code, o.json?.source], [0, 'server'])
eq('server --as graph --out: 書いたファイル', readdirSync(out).sort(), ['image1.png', 'image2.png'])
check('server --as graph --out: nodes がある', (o.json?.sheets?.[0]?.nodes ?? []).length === 9, o.out.slice(0, 200))

// 5. 断る --as はサーバーでも同じ
const bad = xcel(['drawing', 'srv.xlsx', '--as', 'xwb'], PORT)
eq('server --as xwb: 終了コード 1、標準出力は空', [bad.code, bad.out], [1, ''])
console.log('  stderr:', bad.err.trim())

done()
