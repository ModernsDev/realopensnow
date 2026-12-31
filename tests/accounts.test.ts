import { test } from 'node:test'
import assert from 'node:assert/strict'
import { defaultRange, defaultWeights } from '../src/weather.ts'
import { metric } from '../src/units.ts'
import { defaultChartLayers } from '../src/chartLayers.ts'
// @ts-expect-error Worker modules have no type declarations
import { validUserData } from '../worker/accounts.mjs'

const location = { id: 'custom-a', name: '后山', lat: 45, lon: 7, elevation: 2000, timezone: 'Europe/Rome', createdOn: '2026-11-26' }
const settings = { compare: [], customLocations: [], weights: defaultWeights, hidden: [], units: metric, chartLayers: defaultChartLayers }

test('cloud comparisons accept only distinct catalog and own custom ids', () => {
  const data = { ...settings, forecastRange: defaultRange }
  assert.ok(validUserData(data))
  assert.ok(validUserData({ ...data, compare: ['niseko', 'custom-a'], customLocations: [location] }))
  assert.ok(!validUserData({ ...data, compare: ['alta', 'alta'] }))
  assert.ok(!validUserData({ ...data, compare: ['custom-a'] }))
  assert.ok(!validUserData({ ...data, customLocations: [location, location] }))
})

test('cloud settings require valid preferences and a complete date range', () => {
  const data = { ...settings, forecastRange: defaultRange }
  assert.ok(!validUserData({ ...data, weights: {} }))
  assert.ok(!validUserData({ ...data, hidden: ['nope'] }))
  assert.ok(!validUserData({ ...data, units: { snow: 'cm' } }))
  assert.ok(!validUserData({ ...data, extra: 1 }))
  assert.ok(!validUserData(settings))
  assert.ok(!validUserData({ ...data, chartLayers: { ...defaultChartLayers, range: 'no' } }))
  for (const forecastRange of [[6, -7], [-8, 0], [0, 15], [0.5, 2], [0]]) assert.ok(!validUserData({ ...settings, forecastRange }))
})
