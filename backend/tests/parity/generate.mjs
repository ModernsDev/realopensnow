import { mkdirSync } from 'node:fs'
import { generateAccuracy } from './accuracy.mjs'
import { generatePages } from './page.mjs'
import { generateRefresh } from './refresh.mjs'

mkdirSync(new URL('../fixtures/expected/', import.meta.url), { recursive: true })
await generatePages()
await generateRefresh()
await generateAccuracy()
