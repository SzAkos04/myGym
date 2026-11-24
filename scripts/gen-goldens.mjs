// Writes the test fixtures GymKit's tests read, from the web app's own code (read only):
//   demo-state.json       the demo build's profile (lib/demoSeed.js buildDemoState): every kind of data
//                         the web writes, routines, a long history, weigh-ins, measurements
//   native-contract.json  frontend/src/fork/native-contract.json, what this app writes (see its _about)
// demo-state.json differs on every run (the seed uses today and random ids): commit it only when the web's shape changed.
// Run: node scripts/gen-goldens.mjs  (MYGYM_REPO defaults to ~/Projects/myGym). Node is needed only here.
import { writeFileSync, copyFileSync } from 'node:fs'
import { homedir } from 'node:os'
const repo = process.env.MYGYM_REPO || `${homedir()}/Projects/myGym`
const out = new URL('../GymKit/Tests/GymKitTests/Fixtures/', import.meta.url).pathname
const { buildDemoState } = await import(`${repo}/frontend/src/lib/demoSeed.js`)
writeFileSync(out + 'demo-state.json', JSON.stringify(buildDemoState()))
copyFileSync(`${repo}/frontend/src/fork/native-contract.json`, out + 'native-contract.json')
console.log('written to', out)
