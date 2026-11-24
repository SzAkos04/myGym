// The exercise catalogue the app ships with (GymKit/Sources/GymKit/Resources/catalogue.json): the web's
// CATALOGUE (lib/exercises.js: the dataset with the muscle-map layer applied) and its id aliases.
// Run after the web's catalogue changes: node scripts/gen-catalogue.mjs (MYGYM_REPO defaults to ~/Projects/myGym).
import { writeFileSync } from 'node:fs'
import { homedir } from 'node:os'
const repo = process.env.MYGYM_REPO || `${homedir()}/Projects/myGym`
const { CATALOGUE } = await import(`${repo}/frontend/src/lib/exercises.js`)
const { EXALIAS } = await import(`${repo}/frontend/src/lib/exercises-data.js`)
const out = new URL('../GymKit/Sources/GymKit/Resources/catalogue.json', import.meta.url).pathname
writeFileSync(out, JSON.stringify({ exercises: CATALOGUE, alias: EXALIAS }))
console.log(`${CATALOGUE.length} exercises, ${Object.keys(EXALIAS).length} aliases → ${out}`)
