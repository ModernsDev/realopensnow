import { test } from 'node:test'
import assert from 'node:assert/strict'
import { confirmForecastRange, pendingForecastRange, readForecastRange, saveForecastRange } from '../src/forecastRange.ts'

test('only the matching account and latest saved dates clear a pending resort range', () => {
  const values = new Map<string, string>()
  const storage = () => ({
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => values.set(key, value),
    removeItem: (key: string) => values.delete(key),
  })
  saveForecastRange([-3, 6], storage, 'a')
  saveForecastRange([-3, 14], storage, 'a')
  assert.deepEqual(readForecastRange(storage), [-3, 14])
  assert.equal(pendingForecastRange('b', storage), undefined)
  confirmForecastRange('b', [-3, 14], storage)
  confirmForecastRange('a', [-3, 6], storage)
  assert.deepEqual(pendingForecastRange('a', storage), [-3, 14])
  confirmForecastRange('a', [-3, 14], storage)
  assert.equal(pendingForecastRange('a', storage), undefined)
  assert.deepEqual(readForecastRange(storage), [-3, 14])
})
