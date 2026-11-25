// Goldens for how the web writes sets and numbers in English: history.js setLabel, format.js fmtNum, speed.js fmtSpeed.
import { rng, some, U, run, write, lib, IDS } from './lib.mjs'
const H = await lib('history.js'), F = await lib('format.js'), SP = await lib('speed.js')
const r = rng(66)
const times = (n, f) => Array.from({ length: n }, f)
const side = () => some(r, { w: [U, 0, 15, 22.5], r: [U, 0, 7, 8], done: [U, true, false], rir: [U, U, 1], rpe: [U, U, 8.5],
  type: [U, U, 'dropset', 'restpause'], drops: [U, [{ w: 10, r: 6 }]], clusters: [U, [{ r: 3 }, { r: 2 }]] })
const row = () => {
  const o = some(r, {
    w: [U, 0, 2.5, 60, 62.5, 1234.5, 101.25, -2.5, '40'], r: [U, 0, 5, 8, 12, '10'], done: [U, true, false],
    sec: [U, U, 0, 45, 90], min: [U, U, 20, 7.5], speed: [U, U, 8.5, 0], incline: [U, U, 2, 0, 4.25],
    failure: [U, U, true], phase: [U, U, 'warmup'], rir: [U, U, 0, 2, 1.5], rpe: [U, U, 8, 9.5],
    type: [U, U, 'dropset', 'restpause'], drops: [U, () => times(1 + Math.floor(r.next() * 2), () => ({ w: r.pick([80, 47.5, 0]), r: r.pick([6, 0, 4]) }))],
    clusters: [U, () => times(1 + Math.floor(r.next() * 3), () => ({ r: r.pick([3, 2, 1, 0, 20]) }))]
  })
  if (r.chance(0.2)) o.sides = { L: side(), R: side() }
  return o
}
const cfg = () => r.pick([U, null, some(r, {
  id: [U, r.pick([...IDS.bar, IDS.db[0], IDS.bw[0], IDS.cardio[0], IDS.onearm[0]])], mode: [U, U, 'reps', 'time', 'cardio'],
  bodyweight: [U, U, true, false], dbLoad: [U, U, 'each', 'total'], side: [U, U, true], intensifier: [U, U, { type: 'restpause' }]
})])
write('labels', {
  setLabel: run(H.setLabel, times(1200, () => [r.pick([...IDS.bar, IDS.db[0], IDS.bw[0], IDS.cardio[0], 'nope']), row(), cfg(), r.pick([U, 'kmh', 'mph'])])),
  fmtNum: run(F.fmtNum, times(120, () => [r.pick([0, 1, 62.5, 62.45, 62.55, 1234.56, 1e6, -2.25, 0.05, '7.5', NaN, 999.95])])),
  fmtSpeed: run(SP.fmtSpeed, times(60, () => [r.pick([0, 8, 8.55, 12, U, '10']), r.pick([U, 'kmh', 'mph'])])),
})
