// covers: src/xlsx/drawing_read.mbt, src/view/drawing.mbt, src/view/read.mbt, cmd/xcel/main.mbt, cmd/xcel-serve/read.mbt
// 図の部品を壊したブックを開いたサーバーで、drawing は断り、sheets は止まらない。start.sh broken.xlsx の後に流す。
import { join } from 'node:path'
import { PORT, WORK, check, done, eq, xcel } from './lib'
import { picsCounts } from './expected'

const d = xcel(['drawing', 'srv.xlsx'], PORT)
eq('broken server drawing: 終了コード 1、標準出力は空', [d.code, d.out], [1, ''])
console.log('  stderr:', d.err.trim())
const p = xcel(['drawing', 'srv.xlsx', '--sheet', 'Pics'], PORT)
eq('broken server --sheet Pics: source server、図 1 つ、unplaced_media null', [p.code, p.json?.source, p.json?.sheets?.[0]?.objects?.length, p.json?.unplaced_media], [0, 'server', 1, null])
console.log('  unplaced_media_error:', p.json?.unplaced_media_error)
const s = xcel(['sheets', 'srv.xlsx'], PORT)
eq('broken server sheets: 終了コード 0', s.code, 0)
check('broken server sheets: Draw だけ {"error"}', typeof s.json?.[0]?.drawing?.error === 'string', s.json?.[0])
eq('broken server sheets: ほか', s.json?.slice(1).map((x: any) => x.drawing), [null, picsCounts, null])
const r = xcel(['read', 'srv.xlsx', '--sheet', 'Draw'], PORT)
eq('broken server read: 図の部品と関係なく読める', [r.code, r.json?.source], [0, 'server'])
done()
