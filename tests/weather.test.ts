import { test } from 'node:test'
import assert from 'node:assert/strict'
import { rangeSeries, dailyReport, forecastExpired, forecast, spread, value, type Forecast } from '../src/weather.ts'
import { resorts } from '../src/catalog.ts'

test('forecast reads the site API, rebuilds the report and shows the API error text', async t => {
  const [resort, point] = [resorts[0], resorts[0].points[3]]
  const { lat, lon } = point.coordinates.value!
  const payload = { dates: ['2026-11-17'], daily: {}, query: { resortId: resort.id, pointId: point.id, lat, lon, elevation: point.elevation.value!, timezone: resort.timezone } } as unknown as Forecast
  const fetch = t.mock.method(globalThis, 'fetch', async (input: URL | string, init: RequestInit) => {
    assert.equal(String(input), `/api/forecast/${point.id}`)
    assert.equal(new Headers(init.headers).get('accept-language'), 'zh')
    return Response.json(payload)
  })
  const data = await forecast(resort, point)
  assert.deepEqual(data.report, dailyReport(payload, resort))
  fetch.mock.mockImplementationOnce(async () => Response.json({ error: '天气服务暂不可用，请稍后重试。' }, { status: 502 }))
  await assert.rejects(forecast(resort, point), /天气服务暂不可用/)
  fetch.mock.mockImplementationOnce(async () => new Response('', { status: 503 }))
  await assert.rejects(forecast(resort, point), /失败.*503/)
})
test('forecast expires at six hours or when the resort advances to its next civil date', () => {
  const data = {
    fetched: '2026-11-17T12:00:00Z',
    dates: ['2026-11-17'],
    timezone: 'Asia/Tokyo',
  } as Forecast
  assert.equal(forecastExpired(data, Date.parse('2026-11-17T14:59:59Z')), false)
  assert.equal(forecastExpired(data, Date.parse('2026-11-17T15:00:00Z')), true)
  assert.equal(forecastExpired({ ...data, timezone: 'America/Denver' }, Date.parse('2026-11-17T18:00:00Z')), true)
})

test('weighted blend uses fixed weights, renormalizes over available models and needs at least two', () => {
  const daily = {
    snowfall_sum_ecmwf_ifs025: [10, null, null, 0],
    snowfall_sum_gfs_seamless: [20, 20, null, 0],
    snowfall_sum_icon_seamless: [40, 40, 40, 0],
  }
  const data = { dates: ['a', 'b', 'c', 'd'], daily } as unknown as Forecast
  assert.deepEqual(data.dates.map((_, i) => value(data, 'snowfall_sum', 'weighted', i)), [20, 30, null, 0])
  assert.deepEqual(spread(data, 'snowfall_sum', 0), { low: 10, high: 40 })
  assert.equal(spread(data, 'snowfall_sum', 2), null)
})

test('timeline ranges split into past days before today and forecast days from today', () => {
  const day = (dates: string[]) => ({ dates, daily: { snowfall_sum_gfs_seamless: dates.map((_, i) => i) } })
  const past = day(['p7', 'p6', 'p5', 'p4', 'p3', 'p2', 'p1'])
  const extended = { ...day(Array.from({ length: 15 }, (_, i) => `f${i}`)), modelStatus: {} } as unknown as Forecast
  const data = { ...extended, past, extended }
  const dates = (from: number, to: number) => { const r = rangeSeries(data, from, to); return [r.past?.dates.join() ?? null, r.future?.dates.join() ?? null] }
  assert.deepEqual(dates(-7, 6), ['p7,p6,p5,p4,p3,p2,p1', 'f0,f1,f2,f3,f4,f5,f6'])
  assert.deepEqual(dates(-3, -2), ['p3,p2', null])
  assert.deepEqual(dates(-1, 0), ['p1', 'f0'])
  assert.deepEqual(dates(8, 14), [null, 'f8,f9,f10,f11,f12,f13,f14'])
})

test('model agreement labels describe snowfall spread across visible models', async () => {
  const { agreement, snowAgreement, totalAgreement } = await import('../src/weather.ts')
  assert.equal(agreement([5]), null)
  assert.deepEqual(agreement([0, 0.5, 1.5]), { level: 'agree', count: 3 })
  assert.deepEqual(agreement([10, 12, 14]), { level: 'agree', count: 3 })
  assert.equal(agreement([10, 15, 25])!.level, 'split')
  assert.equal(agreement([5, 20, 40])!.level, 'wide')
  assert.deepEqual(agreement([0, 0, 0, 4]), { level: 'uncertain', count: 4 })
  const f = { dates: ['a', 'b'], hidden: ['icon_seamless'], daily: { snowfall_sum_ecmwf_ifs025: [0, 10], snowfall_sum_gfs_seamless: [0, 2], snowfall_sum_icon_seamless: [30, 30], snowfall_sum_gem_global: [5, null] } }
  assert.deepEqual(snowAgreement(f, 0), { level: 'uncertain', count: 3 })
  assert.deepEqual(totalAgreement(f), { level: 'split', count: 2 })
  assert.deepEqual(totalAgreement(f, [0]), { level: 'uncertain', count: 3 })
})
