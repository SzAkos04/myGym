// Goldens for starting, moving through and finishing a session: session-start.js, session-merge.js,
// supersetFlow.js, plates.js, finish-workout.js, onerm.js. Histories come from the same generator idea as
// progression.mjs: one exercise logged over time, plus routines that plan several exercises.
import { rng, some, U, run, write, lib, IDS } from './lib.mjs'
const SS = await lib('session-start.js'), SM = await lib('session-merge.js'), SF = await lib('supersetFlow.js')
const PL = await lib('plates.js'), FW = await lib('finish-workout.js'), OR = await lib('onerm.js'), P = await lib('progression.js')
const r = rng(64)
const times = (n, f) => Array.from({ length: n }, f)
const N = 60
const ids = () => r.pick([...IDS.bar, ...IDS.db, IDS.lever[0], IDS.bw[0], IDS.cardio[0], IDS.legs[0], IDS.onearm[0], IDS.cable[0], IDS.kb[0], 'nope'])

const cfg = id => {
  const c = some(r, {
    sets: [U, 2, 3, 4], reps: [U, 5, 8, 10, 12], weight: [U, 0, 20, 40, 60], inc: [U, U, 2, 5], repsMin: [U, U, 6, 8], setsMax: [U, U, 5],
    prog: [U, 'linear', 'double', 'triple', 'greyskull', 'off'], side: [U, U, U, true], warmupSets: [U, U, 1, 2], lastToFailure: [U, U, true],
    backoff: [U, U, U, true], dbLoad: [U, U, 'each', 'total'], sg: [U, U, 'g1', 'g2'], restSec: [U, U, 60, 120], warmupRestSec: [U, U, 45],
    intensifier: [U, U, U, () => r.pick([{ type: 'dropset', count: 2, pct: 20 }, { type: 'restpause', totalReps: 12, restSec: 15 }])],
    pyramid: [U, U, U, U, [12, 10, 8], ['max', 8]], mode: [U, U, U, 'time'], sec: [U, 30]
  })
  c.id = id
  if (c.mode === 'time' && !c.sec) c.sec = 30
  return c
}
const logged = (c, i) => {
  const timed = c.mode === 'time'
  const n = Number(c.sets) || 3
  const w = (Number(c.weight) || 40) + i * 2.5
  return times(n, () => timed ? { sec: r.pick([30, 20]), w: 0, done: true } : { w, r: r.pick([c.reps || 8, (c.reps || 8) - 2]), done: r.chance(0.9), ...(r.chance(0.3) ? { at: 1760000000000 + i * 86400000 + Math.floor(r.next() * 3600000) } : {}) })
}
const state = () => {
  const routines = times(1 + Math.floor(r.next() * 3), (_, k) => ({ id: 'r' + (k + 1), name: r.pick(['Push', 'Pull', 'Legs', 'Upper']), prog: r.pick([U, 'double']), excludeFromProgression: r.pick([U, U, U, true]), ex: times(1 + Math.floor(r.next() * 4), () => cfg(ids())) }))
  const workouts = times(Math.floor(r.next() * 6), i => {
    const rt = r.pick(routines)
    return { id: 'w' + i, d: `2026-10-${String(1 + i).padStart(2, '0')}`, start: 1760000000000 + i * 86400000, routineIds: [rt.id], entries: rt.ex.map(c => ({ id: c.id, rid: rt.id, sets: logged(c, i), target: { ...c }, ...(r.chance(0.5) ? { planned: P.plannedOf(c) } : {}) })) }
  })
  const o = some(r, {
    unit: [U, 'kg', 'lb'], startFrom: [U, U, 'last', 'plan'], oneRmFormula: [U, 'epley', 'weighted', 'brzycki', 'mayhew', 'x'],
    plates: [U, U, () => ({ [r.pick(['kg', 'lb'])]: r.pick([{ 20: 2, 10: 2, 5: 2, 2.5: 2, 1.25: 2, _ts: 1 }, { 25: 4, 15: 1, 0.5: 2 }, { 45: 3, 10: 2, 2.5: 1 }, { _ts: 1 }]) })],
    dumbbells: [U, U, () => ({ kg: { weights: [2, 4, 6, 8, 10, 12.5, 15, 20, 25] } })], barWeights: [U, U, () => ({ [IDS.bar[0]]: r.pick([0, 15]) })],
    loadKind: [U, U, () => ({ [ids()]: { kind: r.pick(['pairs', 'single', 'pulley', 'none', 'x']) } })], dbLoad: [U, U, () => ({ [IDS.db[0]]: { mode: 'total' } })]
  })
  return { ...o, routines, workouts, exWeights: {} }
}
const active = S => {
  const { entries, routineIds } = SM.buildCombinedEntries(S, S.routines.map(x => x.id).slice(0, 1 + Math.floor(r.next() * 2)))
  // the lifter ticks some sets, edits some weights by hand, writes a note
  const ticked = entries.map(e => ({ ...e, sets: e.sets.map((s, k) => {
    const done = r.chance(0.7)
    const o = { ...s, done, ...(done && r.chance(0.6) ? { at: 1770000000000 + k * 120000 + Math.floor(r.next() * 60000) } : {}) }
    if (r.chance(0.1)) o.weightOrigin = 'manual'
    if (r.chance(0.05)) o.planSec = 45
    if (o.sides && done) { o.sides = { L: { ...o.sides.L, done: true, ...(r.chance(0.2) ? { weightOrigin: 'manual' } : {}) }, R: { ...o.sides.R, done: r.chance(0.8) } } }
    return o
  }), ...(r.chance(0.2) ? { note: r.pick(['  narrower grip ', '']), notePin: r.chance(0.5) } : {}) }))
  return { id: 'a1', d: '2026-11-24', start: 1770000000000, routineIds, name: 'Push', bw: r.pick([null, 80]), cur: 0, entries: ticked, ...(r.chance(0.2) ? { note: ' felt good ' } : {}) }
}
const units = entries => { const u = []; entries.forEach((e, i) => { if (i > 0 && e.sg && entries[i - 1].sg === e.sg) u[u.length - 1].push(i); else u.push([i]) }); return u }
const inv = () => r.pick([U, [], [{ w: 20, n: 2 }, { w: 10, n: 2 }, { w: 5, n: 2 }, { w: 2.5, n: 2 }, { w: 1.25, n: 2 }], [{ w: 25, n: 1 }, { w: 15, n: 3 }, { w: 2.5, n: 1 }], [{ w: 45, n: 4 }, { w: 35, n: 1 }, { w: 10, n: 2 }, { w: 5, n: 2 }, { w: 2.5, n: 1 }]])

write('session', {
  buildPlannedEntry: run(SS.buildPlannedEntry, times(N * 4, () => { const S = state(); const rt = r.pick(S.routines); return [S, r.pick(rt.ex), r.pick([rt, U]), r.pick([U, { noProg: true }])] })),
  buildCombinedEntries: run(SM.buildCombinedEntries, times(N, () => { const S = state(); return [S, r.pick([U, null, 'r1', ['r1', 'r2', 'r1'], ['r9'], []])] })),
  plannedConfigOf: run(SS.plannedConfigOf, times(N, () => [r.pick([U, { target: cfg(ids()), planned: r.pick([U, { sets: 3, reps: 8 }, { sets: 2, sec: 30 }]) }])])),
  deriveSessionName: run(SM.deriveSessionName, times(30, () => [times(Math.floor(r.next() * 6), () => r.pick(['Push', 'Pull', 'Legs']))])),
  nextUnfinishedUnit: run((a, from) => SF.nextUnfinishedUnit(a.entries, units(a.entries), from), times(N, () => [active(state()), r.pick([0, 1, 2, 5])])),
  insertionIndexAfterCurrentUnit: run((a, cur) => SF.insertionIndexAfterCurrentUnit(units(a.entries), cur, a.entries.length), times(N, () => [active(state()), r.pick([0, 1, 3, 9])])),
  restSecFor: run((a, k, def, setRest) => { const u = units(a.entries); return SF.restSecFor(a.entries, u[k % Math.max(1, u.length)], def, setRest) }, times(N * 2, () => [active(state()), r.pick([0, 1, 2]), r.pick([0, 90, 120]), r.pick([U, { idx: 0, sec: 75 }, { idx: 1, sec: 0 }])])),
  warmupRestSecFor: run((a, k, i, rest) => SF.warmupRestSecFor(a.entries[k % Math.max(1, a.entries.length)], i, rest), times(N * 2, () => [active(state()), r.pick([0, 1, 2]), r.pick([0, 1, 2]), r.pick([60, 90])])),
  supersetFlowStep: run((a, k, from) => { const u = units(a.entries); return SF.supersetFlowStep(a.entries, u[k % Math.max(1, u.length)], from) }, times(N * 2, () => [active(state()), r.pick([0, 1, 2]), r.pick([0, 1, 2, 3])])),
  inventoryFor: run(PL.inventoryFor, times(N, () => [state()])),
  plateStack: run(PL.plateStack, times(N * 2, () => [r.pick([0, 1.25, 2.5, 17.5, 20, 21.25, 40, 41.3, 62.5, 100, 160, '30', -5]), inv()])),
  plateDelta: run(PL.plateDelta, times(N, () => [r.pick([[], [20, 10], [20, 10, 2.5, 2.5], [25]]), r.pick([[], [20, 10, 5], [20, 2.5], [25, 25]])])),
  loadKindFor: run(PL.loadKindFor, times(N, () => [state(), r.pick([ids(), cfg(ids()), U, { bodyweight: true, id: ids() }])])),
  baseWeightFor: run(PL.baseWeightFor, times(N, () => [state(), ids()])),
  rowLoad: run(PL.rowLoad, times(N * 2, () => [r.pick(['pairs', 'single', 'pulley', 'none']), r.pick([0, 20, 45, 60, 61.3, 100, 140]), r.pick([0, 20, 45, U]), inv()])),
  dropGridAt: run((S, c, ws) => { const g = PL.dropGrid(S, c); return typeof g === 'function' ? ws.map(g) : { step: g } }, times(N * 2, () => { const S = state(); return [S, cfg(r.pick([...IDS.bar, IDS.db[0], IDS.bw[0], IDS.cable[0]])), [0, 10, 18, 33.3, 47.5, 61, 80]] })),
  sessionEnd: run((a, now, gap) => FW.sessionEnd(a, now, gap), times(N * 2, () => [active(state()), r.pick([1770000600000, 1770003600000, 1770090000000]), r.pick([U, 600000])])),
  // Ticks near the 20-minute gap, with timed holds and cardio rows that run for minutes after their tick.
  sessionEndGaps: run(FW.sessionEnd, times(N * 3, () => {
    let t = 1770000000000
    const rows = times(2 + Math.floor(r.next() * 6), () => {
      t += r.pick([60000, 300000, 1150000, 1200000, 1250000, 1800000, 3600000])
      const kind = r.pick(['reps', 'time', 'cardio', 'side'])
      return kind === 'cardio' ? { min: r.pick([5, 20, 30]), done: true, at: t } : kind === 'time' ? { sec: r.pick([60, 600]), done: r.pick([true, false]), at: t }
        : kind === 'side' ? { sides: { L: { sec: 300, done: true }, R: { sec: 300, done: false } }, at: t } : { w: 60, r: 5, done: true, at: r.pick([t, U, 'x']) }
    })
    return [{ entries: [{ sets: rows }] }, t + r.pick([0, 600000, 1300000, 7200000])]
  })),
  buildCompletedWorkout: run((a, end, prs) => FW.buildCompletedWorkout(a, { end, prs }), times(N * 3, () => [active(state()), 1770003600000, r.pick([[], ['0025']])])),
  estimate1RM: run(OR.estimate1RM, times(N * 2, () => [r.pick([0, 20, 60, 62.5, 100, '80', -5, U]), r.pick([0, 1, 2, 5, 8, 10, 12, 13, 15, 16, 7.5, U]), r.pick([U, 'epley', 'brzycki', 'lombardi', 'oconner', 'mayhew', 'wathan', 'lander', 'weighted', 'x']), r.pick([U, null, 0, 1, 2, 3, -1])])),
  bestSetOf: run((a, k, f) => OR.bestSetOf(a.entries[k % Math.max(1, a.entries.length)], f), times(N * 2, () => [active(state()), r.pick([0, 1, 2]), r.pick([U, 'epley', 'weighted'])])),
  best1RM: run((S, k) => { const id = S.routines[0].ex[k % S.routines[0].ex.length].id; return OR.best1RM(S, id) }, times(N, () => [state(), r.pick([0, 1, 2])])),
  is1RMRecord: run((S, a, k) => { const e = a.entries[k % Math.max(1, a.entries.length)]; return e ? OR.is1RMRecord(S, e.id, e) : null }, times(N * 3, () => { const S = state(); return [S, active(S), r.pick([0, 1, 2])] })),
})

