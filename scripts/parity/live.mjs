// Goldens for the live session (GymKit Live.swift): the bodies of the workout screen's handlers
// (views/Workout.jsx setField, addSet, deleteActiveSet's removal, addWarmup, toggle) and the finish of
// sheets.jsx doFinishWorkout, copied here as they are (they live inside React components, so they cannot be
// imported) and run with the web's own lib functions on sessions built by buildCombinedEntries.
import { rng, some, U, run, write, lib, IDS } from './lib.mjs'
const H = await lib('history.js'), WM = await lib('workout-model.js'), SM = await lib('session-merge.js'), SF = await lib('supersetFlow.js')
const R = await lib('rotation.js'), FMT = await lib('format.js')
const BF = await lib('backfill.js'), FW = await lib('finish-workout.js'), OR = await lib('onerm.js'), X = await lib('exercises.js'), D = await lib('dumbbells.js'), P = await lib('progression.js')
const r = rng(65)
const times = (n, f) => Array.from({ length: n }, f)
const N = 40
const clone = v => JSON.parse(JSON.stringify(v))
const ids = () => r.pick([...IDS.bar, ...IDS.db, IDS.lever[0], IDS.bw[0], IDS.cardio[0], IDS.legs[0], IDS.cable[0]])

const cfg = () => {
  const c = some(r, { sets: [2, 3, 4], reps: [5, 8, 10], weight: [U, 0, 40, 60], prog: [U, 'linear', 'double'], side: [U, U, U, true],
    warmupSets: [U, U, 1, 2], backoff: [U, U, U, true], sg: [U, U, 'g1'], mode: [U, U, U, U, 'time'], sec: [U, 30], lastToFailure: [U, U, true],
    intensifier: [U, U, U, () => r.pick([{ type: 'dropset', count: 2, pct: 20 }, { type: 'restpause', totalReps: 12, restSec: 15 }])] })
  c.id = ids()
  if (c.mode === 'time' && !c.sec) c.sec = 30
  return c
}
const state = () => {
  const routines = times(1 + Math.floor(r.next() * 2), (_, k) => ({ id: 'r' + (k + 1), name: r.pick(['Push', 'Pull', 'Legs']), ex: times(1 + Math.floor(r.next() * 4), cfg) }))
  const workouts = times(Math.floor(r.next() * 4), i => ({ id: 'w' + i, d: `2026-10-0${1 + i}`, start: 1760000000000 + i * 86400000, routineIds: ['r1'],
    entries: routines[0].ex.map(c => ({ id: c.id, rid: 'r1', target: { ...c }, sets: times(c.sets, () => ({ w: (c.weight || 40) + i * 2.5, r: c.reps, done: true })) })) }))
  const S = { unit: r.pick(['kg', 'lb']), routines, workouts, exWeights: r.chance(0.5) ? { [routines[0].ex[0].id]: { w: r.pick([30, 200]), d: '2026-09-01' } } : {},
    ...(r.chance(0.2) ? { dumbbells: { kg: { weights: [2, 4, 6, 8, 10, 12.5, 15, 20] } } } : {}) }
  const { entries, routineIds } = SM.buildCombinedEntries(S, routines.map(x => x.id))
  // some sets already ticked, as mid-session
  entries.forEach(e => e.sets.forEach(s => { if (r.chance(0.4)) { s.done = true; s.at = 1770000000000 + Math.floor(r.next() * 3600000) } }))
  S.active = { id: 'a1', d: '2026-11-24', start: 1770000000000, routineIds, name: 'Push', bw: null, cur: 0, entries, workoutView: 'cards' }
  if (r.chance(0.4)) {
    // a loop of the routines; the earlier sessions of the pass already done, so this one may complete it
    const seq = routines.map(x => x.id).concat(r.chance(0.5) ? ['r9'] : [])
    S.routines.push({ id: 'r9', name: 'Other', ex: [] })
    S.rotation = { id: 'rot', sequence: [...seq].reverse(), label: 'Loop' }
    S.queue = { ids: [...seq].reverse(), since: 1769000000000, startsOn: '2026-01-21', label: 'Loop', rotationId: r.pick(['rot', 'rot', 'coach']) }
    if (seq.includes('r9')) S.workouts.push({ id: 'w-r9', d: '2026-11-20', start: 1769900000000 + 3600000 * 24 * 300, routineIds: ['r9'], name: 'Other', entries: [] })
  }
  return S
}

// --- the web's handler bodies (views/Workout.jsx), on a copy of S.active ---
const setField = (A, idx, i, field, v) => { const e = A.entries[idx]
  if (v == null) delete e.sets[i][field]; else e.sets[i][field] = v
  if (field === 'sec') delete e.sets[i].planSec
  if (field === 'w') { e.sets[i].weightOrigin = WM.WEIGHT_ORIGIN_MANUAL; e.sets = H.cascadeWeight(e.sets, i, v, undefined, e.target?.backoffStep) }
  return A }
const addSet = (A, idx) => { const e = A.entries[idx]
  const l = e.sets[e.sets.length - 1]
  const m = H.modeOf({ ...(e.target || {}), id: e.id })
  if (m === 'cardio') e.sets.push({ min: l ? l.min : (e.target.min || 20), speed: l ? l.speed : (e.target.speed || 8), ...(Number(l?.incline) > 0 ? { incline: Number(l.incline) } : {}), done: false })
  else if (m === 'time') {
    const sec = l ? l.sec : (e.target.sec || 45)
    const w = l ? (l.w || 0) : (e.target.weight || 0)
    if (H.isPerSide({ ...(e.target || {}), id: e.id })) e.sets.push({ sec, w, done: false, side: 'L' }, { sec, w, done: false, side: 'R' })
    else e.sets.push({ sec, w, done: false })
  } else {
    const row = { w: l ? l.w : 0, r: l ? l.r : e.target.reps, done: false, ...(l && l.max ? { max: true } : {}) }
    e.sets.push(H.isPerSide({ ...(e.target || {}), id: e.id }) ? (l && WM.isSideSet(l) ? WM.makeSideSet({ w: l.sides.L.w, r: (l.sides.L.r || 0) * 2 }) : WM.makeSideSet(row)) : row)
  }
  return A }
const removeSetAt = (A, idx, i) => { const e = A.entries[idx]; const [, count] = H.setSpanAt(e.sets, i); if (e.sets.length <= count) return null; e.sets = H.removeRowAt(e.sets, i); return A }
const addWarmup = (S, A, idx) => { const e = A.entries[idx]
  const m = H.modeOf({ ...(e.target || {}), id: e.id })
  const ramp = (m === 'reps' && D.ownedWeightsFor(S, { ...(e.target || {}), id: e.id })) || X.defaultIncrement(e.id, S.unit)
  e.sets = H.insertWarmupRow(e.sets, m, e.target || {}, ramp, H.barFloor(S, e.id))
  return A }
const toggle = (A0, idx, i, side, now) => {
  const A = clone(A0); const old = A0
  let exJustDone = false, workoutDone = false, checked = false
  const e = A.entries[idx]
  if (side) e.sets[i] = WM.toggleSide(e.sets[i], side)
  else e.sets[i].done = !e.sets[i].done
  checked = e.sets[i].done
  if (side ? e.sets[i].sides[side].done : checked) e.sets[i].at = now
  if (checked && e.sets[i].planSec != null) delete e.sets[i].planSec
  if (e.sets[i].done) {
    const units = H.supersetUnits(old.entries)
    const ownUnit = H.unitOf(units, idx)
    const unitDone = ownUnit.every(ui => (ui === idx ? e : old.entries[ui]).sets.every(x => x.done))
    if (unitDone) workoutDone = !SF.nextUnfinishedUnit(old.entries, H.supersetUnits(old.entries), idx)
    if (e.sets.every(x => x.done)) { exJustDone = true; e.topW = H.bestWeightForEntry(e) || null }
  }
  return { active: A, checked: !!checked, exerciseDone: exJustDone, workoutDone }
}
// sheets.jsx doFinishWorkout, a live session
const finish = (S0, now) => {
  const S = clone(S0); const st = S0; const A = st.active
  const prs = [], e1prs = []
  A.entries.forEach(e => {
    const loads = e.sets.filter(s => s.done && !WM.isWarmupRow(s)).map(s => s.w).filter(w => w > 0)
    const mx = loads.length ? loads.reduce((a, b) => X.betterWeight(e.id, a, b)) : 0
    if (X.beatsWeight(e.id, mx, H.bestWeightFor(st, e.id, D.entryDbLoad(e)))) prs.push(e.id)
    const rec = OR.is1RMRecord(st, e.id, e)
    if (rec && !prs.includes(e.id)) e1prs.push({ id: e.id, ...rec })
  })
  const w = FW.buildCompletedWorkout(A, { end: FW.sessionEnd(A, now), prs })
  w.vol = H.workoutVolume(w)
  w.entries.forEach(e => { const mx = H.bestWeightForEntry(e); if (mx > 0 && X.beatsWeight(e.id, mx, (S.exWeights[e.id] || {}).w || 0)) S.exWeights[e.id] = { w: mx, d: w.d } })
  S.workouts.push(w)
  S.active = null
  R.refillAfter(S, w, FMT.isoOf(new Date(now)), now)
  return { state: S, workout: w, prs, e1prs }
}
const pickEntry = S => Math.floor(r.next() * S.active.entries.length)
const pickSet = (S, idx) => Math.floor(r.next() * S.active.entries[idx].sets.length)

write('live', {
  setField: run((S, idx, i, f, v) => setField(S.active, idx, i, f, v), times(N * 3, () => { const S = state(); const idx = pickEntry(S); return [S, idx, pickSet(S, idx), r.pick(['w', 'w', 'r', 'sec', 'rir']), r.pick([null, 0, 42.5, 60, 8, 12])] })),
  addSet: run((S, idx) => addSet(S.active, idx), times(N * 2, () => { const S = state(); return [S, pickEntry(S)] })),
  removeSetAt: run((S, idx, i) => removeSetAt(S.active, idx, i), times(N * 2, () => { const S = state(); const idx = pickEntry(S); return [S, idx, pickSet(S, idx)] })),
  addWarmup: run((S, idx) => addWarmup(S, S.active, idx), times(N * 2, () => { const S = state(); return [S, pickEntry(S)] })),
  toggle: run((S, idx, i, side, now) => toggle(S.active, idx, i, side, now), times(N * 3, () => { const S = state(); const idx = pickEntry(S); const i = pickSet(S, idx); return [S, idx, i, WM.isSideSet(S.active.entries[idx].sets[i]) ? r.pick([U, 'L', 'R']) : U, 1770005000000] })),
  // tick everything, then finish: a whole session end to end
  finishAll: run((S, now) => { let A = S.active; A.entries.forEach((e, idx) => e.sets.forEach((s, i) => { if (!s.done) A = toggle(A, idx, i, undefined, now - 60000 * (i + 1)).active })); return finish({ ...S, active: A }, now) }, times(N * 2, () => [state(), 1770007200000])),
  finishAsIs: run(finish, times(N * 2, () => [state(), r.pick([1770003600000, 1770090000000])])),
  // "Tick all and save" (lib/backfill.js markAllSetsDone, which the web offers when logging a past session)
  markAllSetsDone: run(S => BF.markAllSetsDone(S.active.entries), times(N * 2, () => [state()])),
})
