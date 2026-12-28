import { build } from 'vite'
import { writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const entry = fileURLToPath(new URL('./engine.ts', import.meta.url))
const [bundle] = await build({
  configFile: false,
  publicDir: false,
  logLevel: 'warn',
  build: {
    lib: { entry, formats: ['iife'], name: 'SnowEngine' },
    write: false,
    target: 'safari18',
    rolldownOptions: { treeshake: { moduleSideEffects: false } },
  },
})
writeFileSync(process.argv[2], bundle.output[0].code)
