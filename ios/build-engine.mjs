import { build } from 'vite'
import { writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { gradeOrder, gradeStyle } from '../src/snowQuality.ts'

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

const color = hex => {
  const [r, g, b] = hex.slice(1).match(/../g).map(byte => parseInt(byte, 16))
  return `Color(red: ${r}/255, green: ${g}/255, blue: ${b}/255)`
}
const cases = gradeOrder.map(grade => {
  const { backgroundColor, color: text } = gradeStyle(grade)
  return `        case .${grade}: (${color(backgroundColor)}, ${color(text)})`
})
writeFileSync(process.argv[3], `import SwiftUI

extension Grade {
    static let legendOrder: [Grade] = [${gradeOrder.map(grade => '.' + grade).join(', ')}]

    var colors: (fill: Color, text: Color) {
        switch self {
${cases.join('\n')}
        }
    }
}
`)
