// covers: none
// 流れの共通の関数。作業のフォルダ（XCEL_VERIFY_DIR、既定 ~/.claude/tmp/xcel-drawing-verify）の snap/ のビルドと work/ のブックを使い、
// xcel と xcel-serve は HOME を作業のフォルダの home/ にして動かす（実際の ~/.cache/xcel のトークンとサーバーの記録に触れない）。
import { readFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

export const V = process.env.XCEL_VERIFY_DIR ?? join(homedir(), '.claude/tmp/xcel-drawing-verify')
export const HOME = join(V, 'home')
export const XCEL = join(V, 'snap/_build/native/release/build/cmd/xcel/xcel.exe')
export const SERVE = join(V, 'snap/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe')
export const WORK = join(V, 'work')
/** prepare.sh が選んだポート。 */
export const PORT = readFileSync(join(V, 'port'), 'utf8').trim()

export type Run = { code: number; out: string; err: string; json: any }

export function xcel(args: string[], port: string, cwd = WORK): Run {
  const p = Bun.spawnSync([XCEL, ...args], { cwd, env: { ...process.env, HOME, XCEL_PORT: port } })
  const out = p.stdout.toString()
  const err = p.stderr.toString()
  let json: any = null
  try { json = JSON.parse(out) } catch { try { json = JSON.parse(err) } catch {} }
  return { code: p.exitCode ?? -1, out, err, json }
}

export function token(): string {
  return readFileSync(join(HOME, '.cache/xcel/token'), 'utf8').trim()
}

export async function http(port: string, path: string, body?: unknown): Promise<{ status: number; json: any }> {
  const r = await fetch(`http://127.0.0.1:${port}${path}`, {
    method: body === undefined ? 'GET' : 'POST',
    headers: { 'x-xcel-token': token(), 'content-type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  const text = await r.text()
  let json: any = text
  try { json = JSON.parse(text) } catch {}
  return { status: r.status, json }
}

let failed = 0
export function check(label: string, ok: boolean, detail?: unknown) {
  if (!ok) failed++
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}${ok || detail === undefined ? '' : ' :: ' + JSON.stringify(detail)}`)
}
export function eq(label: string, got: unknown, want: unknown) {
  const g = canon(got)
  const w = canon(want)
  check(label, g === w, { got, want })
}
/** キーの順を揃えた JSON。 */
export function canon(v: unknown): string {
  return JSON.stringify(v, (_k, x) =>
    x && typeof x === 'object' && !Array.isArray(x)
      ? Object.fromEntries(Object.keys(x).sort().map(k => [k, x[k]]))
      : x)
}
export function done() {
  console.log(failed === 0 ? 'ALL PASS' : `${failed} FAILED`)
  process.exit(failed === 0 ? 0 : 1)
}

/** 図の一覧から id で引く（グループの子も）。 */
export function byId(objects: any[], id: number): any {
  for (const o of objects) {
    if (o.id === id) return o
    if (o.children) {
      const c = byId(o.children, id)
      if (c) return c
    }
  }
  return undefined
}
