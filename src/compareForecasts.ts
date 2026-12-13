import { value, type DailySeries, type ForecastWithReport } from './weather.ts'
import { snowQuality, type SnowGrade } from './snowQuality.ts'

export type Metric = 'snow' | 'powder' | 'quality' | 'temp' | 'wind'
export type Cell = { value: number | null; low?: number | null; grade?: SnowGrade }
export type SortKey = 'summary' | number
const gradeScore: Record<SnowGrade, number> = { unknown: 0, none: 0, light: 1, good: 2, excellent: 3, wet: -1, rain: -2 }
export const ascending: Record<Metric, boolean> = { snow: false, powder: false, quality: false, temp: true, wind: true }

export function dayAt(f: ForecastWithReport, offset: number): [DailySeries, number] | null {
  if (offset < 0) {
    const i = f.past.dates.length + offset
    return i >= 0 ? [f.past, i] : null
  }
  return offset < f.extended.dates.length ? [f.extended, offset] : null
}

export function cell(f: ForecastWithReport, metric: Metric, model: string, offset: number): Cell {
  if (metric === 'powder') {
    const evening = dayAt(f, offset - 1)
    const i = evening ? f.periods.dates.indexOf(`${evening[0].dates[evening[1]]}-night`) : -1
    return i < 0 ? { value: null } : { value: value(f.periods, 'snowfall_sum', model, i), grade: snowQuality(f.periods, i).grade }
  }
  const day = dayAt(f, offset)
  if (!day) return { value: null }
  const [s, i] = day
  if (metric === 'snow') return { value: value(s, 'snowfall_sum', model, i) }
  if (metric === 'quality') return { value: value(s, 'snowfall_sum', model, i), grade: snowQuality(s, i).grade }
  if (metric === 'temp') return { value: value(s, 'temperature_2m_max', model, i), low: value(s, 'temperature_2m_min', model, i) }
  return { value: value(s, 'wind_gusts_10m_max', model, i) }
}

export function summarize(metric: Metric, cells: Cell[]): number | null {
  const known = cells.filter(c => metric === 'quality' ? c.grade && c.grade !== 'unknown' : c.value !== null)
  if (!known.length) return null
  if (metric === 'quality') return known.reduce((n, c) => n + gradeScore[c.grade!], 0)
  const values = known.map(c => c.value!)
  if (metric === 'temp') return values.reduce((a, b) => a + b, 0) / values.length
  if (metric === 'wind') return Math.max(...values)
  return values.reduce((a, b) => a + b, 0)
}

const score = (metric: Metric, c: Cell | undefined) => !c ? null : metric === 'quality' ? (c.grade && c.grade !== 'unknown' ? gradeScore[c.grade] : null) : c.value

export function sortRows<T extends { cells: Cell[]; summary: number | null }>(rows: T[], metric: Metric, key: SortKey, asc: boolean, offsets: number[]): T[] {
  const pick = (r: T) => key === 'summary' ? r.summary : score(metric, r.cells[offsets.indexOf(key)])
  return [...rows].sort((a, b) => {
    const [x, y] = [pick(a), pick(b)]
    if (x === null || y === null) return x === null ? (y === null ? 0 : 1) : -1
    return asc ? x - y : y - x
  })
}
