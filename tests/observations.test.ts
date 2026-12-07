import test from 'node:test'
import assert from 'node:assert/strict'
import { amedasDaily, amedasReadings, amedasTemps, amedasWinds, awdbDaily, awdbReadings, cocorahsDaily, cocorahsReadings, expiredObservation, getObservations, nwsReadings, nwsTemps, nwsWinds, observationStations, type NwsObservation } from '../src/observations.ts'

test('AMeDAS distinguishes valid zero and unavailable measurements at the latest completed hour', () => {
  const readings = amedasReadings({
    '20261118031000': { snow24h: [4, 0], snow: [9, 0] },
    '20261118040000': { snow24h: [0, 0], snow: [8, 1], temp: [-1.5, 0], wind: [2, 0] },
    '20261118050000': { snow24h: [7, 0], snow: [8, 0] },
  }, Date.parse('2026-11-17T19:20:00Z'))

  assert.deepEqual(readings, {
    newSnow: { cm: 0, observedAt: Date.parse('2026-11-17T19:00:00Z') },
    depth: null,
    tempC: { value: -1.5, observedAt: Date.parse('2026-11-17T19:00:00Z') },
    windKmh: { value: 7.2, observedAt: Date.parse('2026-11-17T19:00:00Z') },
  })
})

test('AWDB uses the direct SNWD series and the station timestamp offset', () => {
  const series = (ordinal: number, value: number, elementCode = 'SNWD', storedUnitCode = 'in') => ({
    stationElement: { elementCode, ordinal, durationName: 'HOURLY', storedUnitCode, derivedData: false },
    values: [{ date: '2026-11-17 11:00', value, qcFlag: 'V' }],
  })
  const readings = awdbReadings([{ stationTriplet: '766:UT:SNTL', data: [series(2, 23), series(1, 10)] }],
    '766:UT:SNTL', Date.parse('2026-11-17T19:35:00Z'))
  const observedAt = Date.parse('2026-11-17T19:00:00Z')

  assert.deepEqual(readings, { newSnow: null, depth: { cm: 25.4, observedAt } })
  assert.equal(expiredObservation(readings.depth!, Date.parse('2026-11-17T21:59:59Z')), false)
  assert.equal(expiredObservation(readings.depth!, Date.parse('2026-11-17T22:00:00Z')), true)
})

test('CoCoRaHS daily reports use local observation time and preserve trace snowfall', () => {
  const readings = cocorahsReadings({
    obsDateTime: '2026-11-17T06:00:00+00:00',
    depthOfSnowfall: 0, depthOfSnowfallIsTrace: true,
    depthOfSnowOnGround: 1, depthOfSnowOnGroundIsTrace: false,
  }, Date.parse('2026-11-17T19:00:00Z'))

  const observedAt = Date.parse('2026-11-17T11:00:00Z')
  assert.deepEqual(readings, { newSnow: { cm: 0, trace: true, observedAt }, depth: { cm: 2.54, observedAt }, tempC: null, windKmh: null })
  assert.equal(expiredObservation(readings.newSnow!, observedAt + 30 * 3600000, 30), true)
})

test('AWDB reports the 24-hour SNWD increase and treats changes under 2 inches as no new snow', () => {
  const series = (values: [string, number, string?][]) => [{ stationTriplet: '1308:UT:SNTL', data: [{
    stationElement: { elementCode: 'SNWD', ordinal: 1, durationName: 'HOURLY', storedUnitCode: 'in', derivedData: false },
    values: values.map(([date, value, qcFlag = 'V']) => ({ date, value, qcFlag })),
  }] }]
  const now = Date.parse('2026-11-17T20:00:00Z')
  const at = Date.parse('2026-11-17T19:00:00Z')
  const newSnow = (values: [string, number, string?][]) => awdbReadings(series(values), '1308:UT:SNTL', now).newSnow

  assert.deepEqual(newSnow([['2026-11-16 11:00', 20], ['2026-11-17 11:00', 25]]), { cm: 12.7, observedAt: at })
  assert.deepEqual(newSnow([['2026-11-16 11:00', 21], ['2026-11-17 11:00', 22]]), { cm: 0, observedAt: at })
  assert.deepEqual(newSnow([['2026-11-16 11:00', 24], ['2026-11-17 11:00', 22]]), { cm: 0, observedAt: at })
  assert.deepEqual(newSnow([['2026-11-16 09:00', 10], ['2026-11-16 10:00', 20, 'S'], ['2026-11-17 11:00', 25]]), { cm: 38.1, observedAt: at })
  assert.equal(newSnow([['2026-11-16 07:00', 20], ['2026-11-17 11:00', 25]]), null)
  assert.equal(newSnow([['2026-11-17 10:00', 20], ['2026-11-17 11:00', 25]]), null)
})

test('AWDB daily depth gain compares the last valid reading of each local day with the day before', () => {
  const payload = [{ stationTriplet: '1308:UT:SNTL', data: [{
    stationElement: { elementCode: 'SNWD', ordinal: 1, durationName: 'HOURLY', storedUnitCode: 'in', derivedData: false },
    values: [
      ['2026-11-14 22:00', 10], ['2026-11-15 22:00', 15], ['2026-11-15 23:00', 99, 'S'],
      ['2026-11-16 22:00', 16], ['2026-11-17 22:00', 14], ['2026-11-19 22:00', 30],
    ].map(([date, value, qcFlag = 'V']) => ({ date, value, qcFlag })),
  }] }]
  assert.deepEqual(awdbDaily(payload, '1308:UT:SNTL', 'America/Denver', Date.parse('2026-11-21T00:00:00Z')),
    { '2026-11-15': 12.7, '2026-11-16': 0, '2026-11-17': 0 })
})

test('AMeDAS daily snowfall is the valid snow24h at 24:00 JST, credited to the day it ends', () => {
  assert.deepEqual(amedasDaily({
    '20261118000000': { snow24h: [5, 0] },
    '20261119000000': { snow24h: [0, 0] },
    '20261120000000': { snow24h: [3, 1] },
    '20261120010000': { snow24h: [9, 0] },
    '20261121000000': { snow24h: [null, 0] },
  }), { '2026-11-17': 5, '2026-11-18': 0 })
})

const cocorahsRow = (date: string, depthOfSnowfall: number | null, depthOfSnowfallIsTrace = false) =>
  ({ obsDateTime: `${date}T07:00:00+00:00`, depthOfSnowfall, depthOfSnowfallIsTrace, depthOfSnowOnGround: 3, depthOfSnowOnGroundIsTrace: false })

test('CoCoRaHS morning reports credit the previous local day, keep trace as 0 and skip missing snowfall', () => {
  const now = Date.parse('2026-11-17T19:00:00Z')
  assert.deepEqual(cocorahsDaily([
    cocorahsRow('2026-11-18', 4),
    cocorahsRow('2026-11-17', 0, true),
    cocorahsRow('2026-11-16', 1),
    cocorahsRow('2026-11-15', null),
  ], now), { '2026-11-16': 0, '2026-11-15': 2.54 })
})

test('Niseko and Stowe read the stored backend payload for the latest reading and daily history', async t => {
  const now = Date.parse('2026-11-17T19:00:00Z')
  const fetch = t.mock.method(globalThis, 'fetch', async (url: string) => Response.json(url.endsWith('/stowe')
    ? [[cocorahsRow('2026-11-17', 2), cocorahsRow('2026-11-16', 0, true)]]
    : [{ '20261118000000': { snow24h: [6, 0], snow: [40, 0] }, '20261117000000': { snow24h: [0, 0] } }]))
  const stowe = await getObservations(observationStations.stowe!, new AbortController().signal, now)
  assert.equal(stowe.newSnow?.cm, 5.08)
  assert.deepEqual(stowe.daily, { '2026-11-16': 5.08, '2026-11-15': 0 })
  const niseko = await getObservations(observationStations.niseko!, new AbortController().signal, now)
  assert.deepEqual(niseko.newSnow, { cm: 6, observedAt: Date.parse('2026-11-17T15:00:00Z') })
  assert.deepEqual(niseko.daily, { '2026-11-17': 6, '2026-11-16': 0 })
  assert.deepEqual(fetch.mock.calls.map(call => call.arguments[0]), ['/api/observations/stowe', '/api/observations/niseko'])
})

const nwsHours = (date: string, from: number, to: number, o: (h: number) => Partial<NwsObservation>): NwsObservation[] =>
  Array.from({ length: to - from + 1 }, (_, i) => ({ time: `${date}T${String(from + i).padStart(2, '0')}:00:00-07:00`, tempC: -5, windKmh: 10, gustKmh: null, directionDeg: 180, ...o(from + i) }))

test('NWS daily temperature and peak wind need most of the local day', () => {
  const now = Date.parse('2026-12-07T12:00:00Z')
  const observations = [
    ...nwsHours('2026-12-05', 0, 23, h => h === 4 ? { tempC: -12, gustKmh: 60, directionDeg: 350 } : h === 15 ? { tempC: 1, windKmh: 40, directionDeg: null } : {}),
    ...nwsHours('2026-12-06', 0, 10, () => ({})),
    { time: '2026-12-07T05:30:00Z', tempC: null, windKmh: 30, gustKmh: null, directionDeg: 90 },
  ]
  assert.deepEqual(nwsTemps(observations, 'America/Denver', now), { '2026-12-05': { min: -12, max: 1 } })
  assert.deepEqual(nwsWinds(observations, 'America/Denver', now), { '2026-12-05': { kmh: 60, from: 'N' } })
  assert.deepEqual(nwsReadings(observations, now), {
    tempC: { value: -5, observedAt: Date.parse('2026-12-06T17:00:00Z') },
    windKmh: { value: 30, observedAt: Date.parse('2026-12-07T05:30:00Z') },
  })
})

test('Alta reads snow from SNOTEL and temperature and wind from NWS in one payload', async t => {
  t.mock.method(globalThis, 'fetch', async () => Response.json([{ station: 'ALT', observations: nwsHours('2026-12-05', 0, 23, () => ({})) }]))
  const alta = await getObservations(observationStations.alta!, new AbortController().signal, Date.parse('2026-12-06T12:00:00Z'))
  assert.equal(alta.depth, null)
  assert.deepEqual(alta.temps, { '2026-12-05': { min: -5, max: -5 } })
  assert.deepEqual(alta.winds, { '2026-12-05': { kmh: 10, from: 'S' } })
})

test('AMeDAS daily temperatures come from the 00:00 JST record of the next day', () => {
  assert.deepEqual(amedasTemps({
    '20261207000000': { maxTemp: [2.4, 0], minTemp: [-5.7, 0] },
    '20261207001000': { maxTemp: [0.3, 0], minTemp: [0.2, 0] },
    '20261208000000': { maxTemp: [1.9, 1], minTemp: [-2.4, 0] },
  }), { '2026-12-06': { min: -5.7, max: 2.4 } })
})

test('AMeDAS daily max gust and its 16-point direction come from the 00:00 JST record', () => {
  assert.deepEqual(amedasWinds({
    '20261202000000': { gust: [19.9, 0], gustDirection: [12, 0] },
    '20261203000000': { gust: [13.3, 0], gustDirection: [16, 0] },
    '20261203001000': { gust: [1, 0], gustDirection: [4, 0] },
    '20261204000000': { gust: [11.2, 0], gustDirection: [0, 0] },
    '20261205000000': { gust: [11.4, 1], gustDirection: [15, 0] },
  }), { '2026-12-01': { kmh: 71.64, from: 'W' }, '2026-12-02': { kmh: 47.88, from: 'N' } })
})
