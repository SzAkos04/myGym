// Shared by the parity generators: a seeded random source (the same cases every run, so the goldens only
// change when the web's code does), JS values that JSON can carry, and the writer.
import { writeFileSync } from 'node:fs'
import { homedir } from 'node:os'

export const repo = process.env.MYGYM_REPO || `${homedir()}/Projects/myGym`
export const lib = name => import(`${repo}/frontend/src/lib/${name}`)

export function rng(seed) {
  let a = seed >>> 0
  const next = () => { a = (a + 0x6d2b79f5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296 }
  const pick = xs => xs[Math.floor(next() * xs.length)]
  const chance = p => next() < p
  return { next, pick, chance }
}

// An object with only some of the given keys: a key whose picked value is `undefined` is left out, the
// way a row written by an older build simply lacks it.
export const U = undefined
export function some(r, pools) {
  const o = {}
  for (const [k, pool] of Object.entries(pools)) { const v = r.pick(pool); if (v !== U) o[k] = typeof v === 'function' ? v() : v }
  return o
}

const clone = v => (v === undefined ? undefined : JSON.parse(JSON.stringify(v)))

// cases: [{ args: [...] }]; runs fn on a copy of the args (so a mutation can't leak into the golden) and
// records the result. Trailing undefined args are dropped; an undefined result has no `out`.
export function run(fn, argsList) {
  return argsList.map(args => {
    let n = args.length; while (n && args[n - 1] === undefined) n--
    const a = args.slice(0, n)
    const c = { args: a.map(v => (v === undefined ? null : v)) }
    if (a.some(v => v === undefined)) c.undef = a.map((v, i) => (v === undefined ? i : -1)).filter(i => i >= 0)
    // The web throws on some malformed input: nothing to match there, but the port must not crash on it.
    let out
    try { out = fn(...a.map(clone)) } catch { c.throws = true; return c }
    if (out !== undefined) c.out = clone(out)
    return c
  })
}

export function write(name, table) {
  const path = new URL(`../../GymKit/Tests/GymKitTests/Parity/${name}.json`, import.meta.url).pathname
  writeFileSync(path, JSON.stringify(table))
  const n = Object.values(table).reduce((s, cs) => s + cs.length, 0)
  console.log(`${name}: ${Object.keys(table).length} functions, ${n} cases`)
}
