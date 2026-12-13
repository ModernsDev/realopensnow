import { test } from 'node:test'
import assert from 'node:assert/strict'
import { cell, sortRows } from '../src/compareForecasts.ts'
import type { ForecastWithReport } from '../src/weather.ts'

const series = (dates: string[], snow: number[]) => ({ dates, daily: { snowfall_sum_gfs_seamless: snow } })
const f = {
  past: series(['2026-12-11', '2026-12-12'], [1, 2]),
  extended: series(['2026-12-13', '2026-12-14'], [3, 4]),
  periods: { ...series(['2026-12-12-night', '2026-12-13-night'], [5, 6]), daily: { snowfall_sum_gfs_seamless: [5, 6], rain_sum_gfs_seamless: [0, 0], wet_snowfall_sum_gfs_seamless: [0, 0] } },
} as unknown as ForecastWithReport

test('heatmap cells read past days, forecast days and the night before each morning', () => {
  assert.deepEqual([-2, -1, 0, 1, 2].map(o => cell(f, 'snow', 'gfs_seamless', o).value), [1, 2, 3, 4, null])
  assert.deepEqual([0, 1, 2].map(o => cell(f, 'powder', 'gfs_seamless', o).value), [5, 6, null])
})

test('heatmap rows sort by a column with missing values last in both directions', () => {
  const rows = [{ id: 'a', summary: null, cells: [] }, { id: 'b', summary: 3, cells: [] }, { id: 'c', summary: 9, cells: [] }]
  assert.deepEqual(sortRows(rows, 'snow', 'summary', false, []).map(r => r.id), ['c', 'b', 'a'])
  assert.deepEqual(sortRows(rows, 'snow', 'summary', true, []).map(r => r.id), ['b', 'c', 'a'])
})
