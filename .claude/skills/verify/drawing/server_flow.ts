// covers: src/drawing/**, src/xlsx/drawing_read.mbt, src/xlsx/part.mbt, src/xlsx/facts.mbt, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/main.mbt, cmd/xcel/command.mbt, cmd/xcel-serve/read.mbt
// start.sh で work/srv.xlsx を開いた xcel-serve に、xcel drawing と sheets をサーバー越しに当てる。
// 行の挿入（CLI）、列の挿入（HTTP）、シートの名前の変更（HTTP）、シートの追加の後の答えと、--out を確かめる。
// 使い方: start.sh（noalt.xlsx を開く）の後に bun server_flow.ts。サーバーの状態を変えるので、流し直すときは stop.sh と start.sh から流す
import { mkdirSync, readdirSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { PORT, WORK, check, done, eq, http, xcel } from './lib'
import { cmpSync } from './cmp'
import { drawCounts as allCounts, drawObjects as allObjects, picsCounts, picsObjects } from './expected'

// noalt.xlsx は mc:AlternateContent の図（id 15）を持たない
const drawObjects = (...a: number[]) => allObjects(...a).filter(o => o.id !== 15)
const drawCounts = { ...allCounts, shapes: allCounts.shapes - 1 }

const objectsOf = (r: any, sheet: string) => r.json?.sheets?.find((s: any) => s.sheet === sheet)?.objects

// 1. 開いた直後: ファイルと同じ答えを source server で
const a = xcel(['drawing', 'srv.xlsx'], PORT)
eq('server: source', [a.code, a.json?.source], [0, 'server'])
eq('server: Draw の図', objectsOf(a, 'Draw'), drawObjects())
eq('server: Pics の図', objectsOf(a, 'Pics'), picsObjects)
eq('server: unplaced_media', a.json?.unplaced_media, ['xl/media/image3.png'])
const s0 = xcel(['sheets', 'srv.xlsx'], PORT)
eq('server sheets: drawing', s0.json?.map((s: any) => [s.name, s.drawing]),
  [['Draw', drawCounts], ['Empty', null], ['Pics', picsCounts], ['Blank', null]])

// 2. CLI で Draw の 5 行目の前に 2 行を足す（0 から数えて 4 の前）。3 行目の前は、高さ 0 のつなぎ線（D3→F3）の行で、xlsx の保存が断る（今回の変更の外の決まり）
const ins = xcel(['insert-rows', 'srv.xlsx', '--sheet', 'Draw', '5', '2'], PORT)
eq('insert-rows: 終了コード 0', ins.code, 0)
if (ins.code !== 0) console.log('  stderr:', ins.err.trim())
const b = xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('行の挿入の後: アンカーが 2 行下がり、box は同じ', b.json?.sheets?.[0]?.objects, drawObjects(4, 2))
const bp = xcel(['drawing', 'srv.xlsx', '--sheet', 'Pics'], PORT)
eq('行の挿入の後: ほかのシートの図は動かない', bp.json?.sheets?.[0]?.objects, picsObjects)

// 3. HTTP で Draw の A 列の前に 1 列を足す
const c = await http(PORT, '/api/cols/insert', { sheet: 'Draw', at: 0, count: 1 })
eq('/api/cols/insert: 200', c.status, 200)
if (c.status !== 200) console.log('  body:', JSON.stringify(c.json))
const d = xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('列の挿入の後: アンカーが 1 列右へ', d.json?.sheets?.[0]?.objects, drawObjects(4, 2, 0, 1))

// 4. HTTP でシートの名前を変える
const r = await http(PORT, '/api/sheets/rename', { sheet: 'Draw', name: 'Diagram' })
eq('/api/sheets/rename: 200', r.status, 200)
const e = xcel(['drawing', 'srv.xlsx'], PORT)
eq('名前の変更の後: 新しい名前で答える', e.json?.sheets?.map((s: any) => s.sheet), ['Diagram', 'Pics'])
eq('名前の変更の後: 図は同じ', objectsOf(e, 'Diagram'), drawObjects(4, 2, 0, 1))
const old = xcel(['drawing', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('名前の変更の後: --sheet Draw は終了コード 1', [old.code, old.out], [1, ''])
console.log('  stderr:', old.err.trim())
const s1 = xcel(['sheets', 'srv.xlsx'], PORT)
eq('名前の変更の後の sheets', s1.json?.map((s: any) => [s.name, s.drawing]),
  [['Diagram', drawCounts], ['Empty', null], ['Pics', picsCounts], ['Blank', null]])

// 5. シートを足す（図は無い）
const add = await http(PORT, '/api/sheets/add', { name: 'New1' })
eq('/api/sheets/add: 200', add.status, 200)
const f = xcel(['drawing', 'srv.xlsx', '--sheet', 'New1'], PORT)
eq('足したシート: objects が空', [f.code, f.json?.sheets, f.json?.source], [0, [{ sheet: 'New1', objects: [] }], 'server'])
const s2 = xcel(['sheets', 'srv.xlsx'], PORT)
eq('足したシートの sheets の drawing は null', s2.json?.find((s: any) => s.name === 'New1')?.drawing, null)

// 6. --out をサーバー越しに
const out = join(WORK, 'srv-out')
rmSync(out, { recursive: true, force: true })
mkdirSync(out)
const g = xcel(['drawing', 'srv.xlsx', '--sheet', 'Diagram', '--out', 'srv-out'], PORT)
eq('server --out: 終了コード 0 と source', [g.code, g.json?.source], [0, 'server'])
eq('server --out: files', g.json?.files, {
  'xl/media/image1.png': 'srv-out/image1.png', 'xl/media/image2.png': 'srv-out/image2.png', 'xl/media/image3.png': 'srv-out/image3.png' })
eq('server --out: 書いたファイル', readdirSync(out).sort(), ['image1.png', 'image2.png', 'image3.png'])
for (const n of ['image1.png', 'image2.png', 'image3.png'])
  check(`server --out: ${n} が元と同じ`, cmpSync(join(out, n), join(WORK, 'orig-' + n)))
const g2 = xcel(['drawing', 'srv.xlsx', '--out', 'srv-out'], PORT)
eq('server --out 2 回め: 終了コード 1', [g2.code, g2.out], [1, ''])

// 7. サーバーが断る: 無いシート
const h = xcel(['drawing', 'srv.xlsx', '--sheet', 'Nope'], PORT)
eq('server 無いシート: 終了コード 1、標準出力は空', [h.code, h.out], [1, ''])
check('server 無いシート: 標準エラーが {"error"}', typeof JSON.parse(h.err || '{}').error === 'string', h.err)
console.log('  stderr:', h.err.trim())

done()
