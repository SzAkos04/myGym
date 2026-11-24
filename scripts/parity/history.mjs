// Goldens for frontend/src/lib/history.js: building a session's rows from a plan and the history, the
// workout screen's row edits, reading entries back. Rows here carry numbers where the web writes numbers
// (the app's own inputs parse them), so the cases test the logic rather than JavaScript's `'20' + 1`.
import { rng, some, U, run, write, lib, IDS, anyId } from './lib.mjs'
const H = await lib('history.js')
const X = await lib('exercises.js')
const r = rng(62)
const N = 120
const times = (n, f) => Array.from({ length: n }, f)
X.registerCustom([{ id: 'c-1', n: 'My assisted thing', eq: 'leverage machine', bp: 'back', custom: true }])

const ids = () => r.pick([...IDS.bar, ...IDS.db, IDS.lever[0], IDS.bw[0], IDS.cardio[0], IDS.legs[0], IDS.onearm[0], 'c-1', 'nope'])
const W = [0, 2.5, 20, 40, 57.5, 60, 62.5, 100, 101.25]
const R = [0, 1, 5, 6, 8, 10, 12, 16]
const DONE = [true, true, false, U, 1]
const drop = () => ({ w: r.pick([40, 47.5, 30]), r: r.pick([6, 8]) })
const cluster = () => ({ r: r.pick([3, 2, 1]), restSec: r.pick([15, 20]) })
const side = () => some(r, { w: W, r: R, done: DONE, rir: [U, U, 0, 2], rpe: [U, U, 8], weightOrigin: [U, U, 'manual'] })
const row = (kind = r.pick(['reps', 'reps', 'reps', 'time', 'cardio'])) => {
  const o = kind === 'cardio' ? some(r, { min: [U, 10, 20, 0], speed: [U, 8, 10.5], incline: [U, U, 2, 0, '3'], done: DONE })
    : kind === 'time' ? some(r, { sec: [U, 30, 45, 0], w: [U, 0, 10], done: DONE, side: [U, U, 'L', 'R'] })
      : some(r, { w: [U, ...W], r: [U, ...R], done: DONE, rir: [U, U, U, 1, 2], rpe: [U, U, U, 8] })
  if (kind === 'reps') {
    if (r.chance(0.25)) Object.assign(o, r.pick([{ phase: 'warmup' }, { warmup: true }, { phase: 'warmup', warmup: true }]))
    if (r.chance(0.12)) Object.assign(o, { type: 'dropset', drops: times(1 + Math.floor(r.next() * 3), drop) })
    if (r.chance(0.08)) Object.assign(o, { type: 'restpause', clusters: times(1 + Math.floor(r.next() * 3), cluster) })
    if (r.chance(0.1)) o.failure = true
    if (r.chance(0.15)) o.weightOrigin = 'manual'
    if (r.chance(0.1)) o.max = true
    if (r.chance(0.2)) { o.sides = { L: side(), R: side() } }
  }
  if (r.chance(0.3)) o.at = 1763650800000 + Math.floor(r.next() * 3600000)
  return o
}
const rowsOf = (n = Math.floor(r.next() * 6)) => { const k = r.pick(['reps', 'reps', 'time', 'cardio']); return times(n, () => row(k)) }
const target = () => some(r, {
  sets: [U, 3, 4], reps: [U, 5, 8, 10], weight: [U, 0, 60, 62.5], mode: [U, U, 'reps', 'time', 'cardio'], dbLoad: [U, U, 'each', 'total'],
  sec: [U, 45], min: [U, 20], speed: [U, 8], assisted: [U, U, true], side: [U, U, true], intensifier: [U, U, { type: 'restpause', totalReps: 12 }]
})
const entry = () => some(r, {
  id: [ids, ids, ids], sets: [() => rowsOf(), () => rowsOf(), () => rowsOf(0)], target: [U, target, target, null],
  rid: [U, U, 'r1', 'r2'], noProg: [U, U, U, true], planned: [U, U, () => ({ sets: 3, reps: 8, weight: 60 })],
  sg: [U, U, U, 'g1', 'g2'], sgName: [U, U, 'Arms', '  long name that goes on and on past forty characters  ', 3], sgRest: [U, U, 90, '60', 0, -5],
  note: [U, U, U, 'go narrower', '   ', 'shoulder twinged'], notePin: [U, U, true], topW: [U, U, 60, 0, '70', -1]
})
const workout = i => some(r, {
  id: [U, () => 'w' + i, () => 'w' + i], d: [() => `2026-${String(1 + (i % 12)).padStart(2, '0')}-${String(1 + (i % 28)).padStart(2, '0')}`, U, '2026-02-30', 'x'],
  start: [U, () => 1760000000000 + i * 86400000, '1760000000000', 'x', null], end: [U, () => 1760003600000 + i * 86400000],
  routineIds: [U, ['r1'], ['r2', 'r1'], 'r1', null, []], routineId: [U, 'r1', 'r2', null],
  entries: [() => times(1 + Math.floor(r.next() * 4), entry)], excludeFromProgression: [U, U, U, U, true]
})
const S = () => {
  const o = some(r, {
    unit: [U, 'kg', 'lb'], exWeights: [U, () => ({ [ids()]: { w: r.pick([50, 0, 72.5]), d: '2026-11-01' } })],
    barWeights: [U, U, () => ({ [ids()]: r.pick([0, 15]) })], dbLoad: [U, U, () => ({ [IDS.db[0]]: { mode: 'total' } })],
    sideEx: [U, U, () => ({ [ids()]: { on: r.pick([true, false]) } })], exNotes: [U, U, () => ({ [ids()]: r.pick(['  keep elbows in ', '', '  ']) })],
    effort: [U, 'rir', 'rpe', 'none', 'x'], showRir: [U, U, true], bodyweight: [() => times(Math.floor(r.next() * 3), (_, k) => ({ d: '2026-11-0' + (k + 1), w: 80 + k }))],
    active: [U, U, () => ({ editingWorkoutId: r.pick(['w1', 'w2', '2026-02-03|undefined']) })]
  })
  o.workouts = times(Math.floor(r.next() * 7), (_, i) => workout(i))
  return o
}
const cfg = () => some(r, {
  id: [ids, ids, ids], sets: [U, 1, 3, 4, '3', 2.5, 0, -1], reps: [U, 5, 8, 10, 0, 16], weight: [U, 0, 40, 60, 62.5],
  mode: [U, U, 'reps', 'time', 'cardio', 'x'], sec: [U, 30, 0], min: [U, 15], speed: [U, 9], side: [U, U, U, true],
  bodyweight: [U, U, true, false], warmupSets: [U, U, 1, 2, 3, '2', 9, -1], pyramid: [U, U, U, [12, 10, 8], ['max', 8, 6, 'max'], []],
  pyramidWeight: [U, U, [60, 55], []], intensifier: [U, U, U, () => some(r, { type: ['dropset', 'restpause', 'x'], count: [U, 1, 2, 3, '2', 0], pct: [U, 10, 20, 25], restSec: [U, 15, 3, '20'], totalReps: [U, 12, 9, 5.5, 0] })],
  lastToFailure: [U, U, true, 'true'], dbLoad: [U, U, 'each']
})
// One exercise trained by two routines and freestyle, over several sessions: "last time" per routine.
const twoRoutines = () => {
  const id = r.pick(IDS.bar)
  const workouts = times(2 + Math.floor(r.next() * 5), (_, i) => {
    const rid = r.pick(['r1', 'r2', U])
    const w = { id: 'w' + i, d: `2026-10-${String(1 + i).padStart(2, '0')}`, start: 1760000000000 + i * 86400000, routineIds: rid ? [rid] : [] }
    const e = { id, sets: times(3, () => ({ w: r.pick([60, 62.5, 80, 85]), r: r.pick([0, 5, 8]), done: r.pick([true, true, false]) })), ...(r.chance(0.6) && rid ? { rid } : {}), ...(r.chance(0.1) ? { noProg: true } : {}) }
    w.entries = r.chance(0.3) ? [{ id: 'other', sets: [], rid: 'r9' }, e] : [e]
    return w
  })
  return { id, S: { workouts, exWeights: {} } }
}
// Warm-ups in front of the work sets, as a planned session lays them out.
const ramped = () => {
  const k = r.pick(['reps', 'reps', 'time'])
  const warm = times(1 + Math.floor(r.next() * 3), () => ({ ...row(k), phase: 'warmup', warmup: true }))
  return [...warm, ...times(1 + Math.floor(r.next() * 3), () => { const o = row(k); delete o.phase; delete o.warmup; return o })]
}
const opts = () => some(r, { rid: [U, U, 'r1', 'r2'], preferLast: [U, U, true], useTarget: [U, U, true], planReps: [U, U, true], step: [U, 2.5, 5, 1.25, [2, 4, 6, 8, 10, 12.5, 15, 20, 25, 30]] })
const steps = [U, 2.5, 5, 1, [2, 4, 6, 8, 10, 12.5, 15, 20]]
const anyRows = () => rowsOf(Math.floor(r.next() * 7))
const items = () => times(Math.floor(r.next() * 6), () => some(r, { id: [ids], sg: [U, U, 'a', 'b', 'sg-0-1'], sgName: [U, 'Pair'], sgRest: [U, 60] }))

write('history', {
  workoutAt: run(H.workoutAt, times(N, (_, i) => [r.pick([workout(i), U, null, { start: Infinity }, { d: '2026-13-01' }, { d: '2026-04-31' }])])),
  modeOf: run(H.modeOf, times(N, () => [r.pick([cfg(), U, null, 0, ''])])),
  isBw: run(H.isBw, times(N, () => [r.pick([cfg(), U, null])])),
  isPerSide: run(H.isPerSide, times(N, () => [r.pick([cfg(), U])])),
  sideReps: run(H.sideReps, times(40, () => [r.pick([U, 0, 15, 16, '9', null])])),
  setsFromRows: run(H.setsFromRows, times(N, () => [cfg(), r.pick([0, 3, 5, '4', -2, U])])),
  fmtSec: run(H.fmtSec, times(60, () => [r.pick([U, 0, 5, 59.6, 60, 90, 3605, '45', -3, null])])),
  stepEffort: run(H.stepEffort, times(N, () => [r.pick(['rir', 'rpe', 'x']), r.pick([U, null, 0, 0.5, 6, 6.5, 9.5, 10, 3]), r.pick([1, -1])])),
  capEffort: run(H.capEffort, times(80, () => [r.pick(['rir', 'rpe', 'x']), r.pick([U, null, 4, 12])])),
  effortOf: run(H.effortOf, times(80, () => [r.pick([S(), U, null])])),
  defaultConfig: run(H.defaultConfig, times(N, () => [ids(), r.pick([U, U, 'reps', 'time', 'cardio']), S()])),
  cleanupSg: run(ex => { H.cleanupSg(ex); return ex }, times(N, () => [items()])),
  pairAdjacent: run(H.pairAdjacent, times(N, () => { const it = items(); return [it, r.pick([0, 1, 2]), r.pick([0, 1, 2, 3]), r.pick([U, U, 'given'])] })),
  unpairSuperset: run(H.unpairSuperset, times(N, () => [items(), r.pick([0, 1, 2, 4])])),
  supersetUnits: run(H.supersetUnits, times(N, () => [items()])),
  sessionSections: run(H.sessionSections, times(N, () => [r.pick([times(Math.floor(r.next() * 6), entry), U])])),
  moveSupersetUnit: run(H.moveSupersetUnit, times(N, () => [items(), r.pick([0, 1, 2, 3]), r.pick([1, -1, 2])])),
  moveRoutineEntry: run(H.moveRoutineEntry, times(N, () => [items(), r.pick([0, 1, 2, 3, -1]), r.pick([1, -1])])),
  entryExcluded: run(H.entryExcluded, times(N, (_, i) => [workout(i), entry()])),
  entryRoutineId: run(H.entryRoutineId, times(N, (_, i) => { const w = workout(i); return [w, r.pick(w.entries)] })),
  lastEntryFor: run(H.lastEntryFor, times(N * 2, () => { const s = S(); return [s, r.pick([ids(), ...(s.workouts.flatMap(w => w.entries.map(e => e.id)))].filter(Boolean)), r.pick([U, U, 'r1', 'r2'])] })),
  lastEntryForRoutine: run(H.lastEntryFor, times(N * 3, () => { const t = twoRoutines(); return [t.S, t.id, r.pick([U, 'r1', 'r2', 'r3'])] })),
  buildSetsForRoutine: run(H.buildSets, times(N * 3, () => { const t = twoRoutines(); return [t.S, { ...cfg(), id: t.id }, { ...opts(), rid: r.pick([U, 'r1', 'r2']) }] })),
  rerampRamped: run(H.rerampWarmups, times(N * 3, () => [ramped(), r.pick(steps), r.pick([U, 0, 20, 45])])),
  insertWarmupRamped: run(H.insertWarmupRow, times(N * 2, () => [ramped(), 'reps', cfg(), r.pick(steps), r.pick([U, 0, 20])])),
  pinnedNoteFor: run(H.pinnedNoteFor, times(N, () => [S(), ids()])),
  exNoteFor: run(H.exNoteFor, times(N, () => [S(), ids()])),
  freestyleConfig: run(H.freestyleConfig, times(N, () => [S(), cfg()])),
  bestWeightFor: run(H.bestWeightFor, times(N, () => [S(), ids(), r.pick([U, U, 'each', 'total', 'as'])])),
  buildSets: run(H.buildSets, times(N * 4, () => [S(), cfg(), r.pick([U, opts(), opts()])])),
  barFloor: run(H.barFloor, times(N, () => [S(), ids()])),
  applyIntensifierPlan: run(H.applyIntensifierPlan, times(N * 2, () => [anyRows(), cfg(), r.pick([U, 2.5, 5])])),
  applyFailurePlan: run(H.applyFailurePlan, times(N, () => [anyRows(), r.pick([cfg(), U, { lastToFailure: true, mode: 'time' }])])),
  workoutVolume: run(H.workoutVolume, times(N, (_, i) => [r.pick([workout(i), U])])),
  workoutDay: run(H.workoutDay, times(N, (_, i) => [r.pick([workout(i), U, { start: 8.7e15 }, { d: '2026-04-31' }])])),
  workoutDuration: run(H.workoutDuration, times(N, (_, i) => [workout(i)])),
  setUnits: run(H.setUnits, times(80, () => [row()])),
  doneUnits: run(H.doneUnits, times(N, () => [row()])),
  setUnitsTotal: run(H.setUnitsTotal, times(80, () => [times(3, entry)])),
  setsDone: run(H.setsDone, times(N, (_, i) => [workout(i)])),
  workSetsDone: run(H.workSetsDone, times(N, (_, i) => [workout(i)])),
  lastBW: run(H.lastBW, times(40, () => [S()])),
  cascadeWeight: run(H.cascadeWeight, times(N * 3, () => { const rows = anyRows(); return [rows, Math.floor(r.next() * (rows.length + 1)), r.pick([null, U, 50, 62.5, 70]), r.pick([U, U, 'L', 'R']), r.pick([U, 0, 2, 2.5])] })),
  rerampWarmups: run(H.rerampWarmups, times(N * 2, () => [anyRows(), r.pick(steps), r.pick([U, 0, 20, 45])])),
  insertWarmupRow: run(H.insertWarmupRow, times(N * 2, () => [anyRows(), r.pick(['reps', 'reps', 'time', 'cardio']), cfg(), r.pick(steps), r.pick([U, 0, 20])])),
  canBeWarmup: run(H.canBeWarmup, times(N, () => [r.pick([row(), U, null])])),
  makeWarmupAt: run(H.makeWarmupAt, times(N, () => { const rows = anyRows(); return [rows, Math.floor(r.next() * (rows.length + 1))] })),
  makeWorkAt: run(H.makeWorkAt, times(N, () => { const rows = anyRows(); return [rows, Math.floor(r.next() * (rows.length + 1))] })),
  setSpanAt: run(H.setSpanAt, times(N, () => { const rows = rowsOf(4); return [rows, Math.floor(r.next() * 4)] })),
  copySpanAt: run(H.copySpanAt, times(N, () => { const rows = rowsOf(4); return [rows, Math.floor(r.next() * 4)] })),
  copyRowAt: run(H.copyRowAt, times(N, () => { const rows = anyRows(); return [rows, Math.floor(r.next() * (rows.length + 1))] })),
  insertRowAt: run(H.insertRowAt, times(N, () => [anyRows(), r.pick([U, 0, 1, 3, 9, -2, 1.5]), row()])),
  removeRowAt: run(H.removeRowAt, times(N, () => { const rows = anyRows(); return [rows, Math.floor(r.next() * (rows.length + 1))] })),
  removeLastSet: run(H.removeLastSet, times(N, () => [anyRows()])),
  metricRowsForEntry: run(H.metricRowsForEntry, times(N, () => [entry(), r.pick([U, 'reps', ' Time', 'cardio', 'x'])])),
  metricModeForEntry: run(H.metricModeForEntry, times(N, () => [entry(), r.pick([U, U, 'time', null])])),
  entriesForExercise: run(H.entriesForExercise, times(N, (_, i) => { const w = workout(i); return [w, r.pick([w.entries[0].id, ids(), U, null, ''])] })),
  completedRepsOf: run(H.completedRepsOf, times(N, () => [row()])),
  bestWeightForEntry: run(H.bestWeightForEntry, times(N * 2, () => [entry()])),
}, { custom: [{ id: 'c-1', n: 'My assisted thing', eq: 'leverage machine', bp: 'back', custom: true }] })
