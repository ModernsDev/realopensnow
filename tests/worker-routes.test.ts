import assert from 'node:assert/strict'
import { timingSafeEqual } from 'node:crypto'
import { registerHooks } from 'node:module'
import { test, type TestContext } from 'node:test'

const generated = `export const assets = new Map(), points = new Set(['alta-base', 'alta-top', 'stowe-base'])
export const catalog = { digest: 'fixture-digest', resorts: { alta: ['alta-top', 'alta-base'], stowe: ['stowe-base'] } }`
const hook = registerHooks({ resolve(specifier, context, next) {
  if (specifier === './generated.js' && context.parentURL?.includes('/worker/')) return { url: 'data:text/javascript,' + encodeURIComponent(generated), shortCircuit: true }
  return next(specifier, context)
} })
const { default: worker } = await import('../worker/index.js')
hook.deregister()

const origin = 'https://snow.example'
const point = '/api/forecast/alta-base'
const regions = '/api/regions/north-america'
const now = Date.parse('2026-11-28T05:30:00Z')
const forecast = { fetched: new Date(now).toISOString(), dates: ['2026-11-27'], timezone: 'America/Denver' }
const unavailable = 'The weather service is unavailable. Please try again later.'

function setup(t: TestContext) {
  const db = { first: t.mock.fn(() => null), all: t.mock.fn(() => ({ results: [] })) }
  const env = {
    BACKEND_ORIGIN: 'https://backend.example',
    ACCESS_CLIENT_ID: 'client', ACCESS_CLIENT_SECRET: 'secret', WORKER_SECRET: 'worker-secret',
    WEATHER_LIMIT: { limit: t.mock.fn(() => ({ success: true })) },
    DB: { prepare: t.mock.fn((_sql: string) => ({ ...db, bind: () => db })) },
  }
  const ctx = { waitUntil: t.mock.fn((_work: Promise<void>) => {}) }
  const cache = {
    put: t.mock.fn(async (_key: Request, _copy: Response) => {}),
    match: t.mock.fn(async (_key: Request): Promise<Response | undefined> => undefined),
  }
  Object.defineProperty(globalThis, 'caches', { value: { default: cache }, configurable: true })
  t.after(() => Reflect.deleteProperty(globalThis, 'caches'))
  t.mock.method(Date, 'now', () => now)
  const upstream = t.mock.method(globalThis, 'fetch', async () => Response.json({ result: true }))
  const error = t.mock.method(console, 'error', () => {})
  const request = (path: string, method = 'GET', headers: Record<string, string> = {}) => worker.fetch(new Request(origin + path, {
    method, headers: { 'cf-connecting-ip': '192.0.2.1', 'accept-language': 'en', origin, ...headers }, body: method === 'POST' ? 'private' : null,
  }), env, ctx)
  return { env, ctx, cache, upstream, error, db, request }
}

async function checkError(response: Response, status: number, error: string) {
  assert.equal(response.status, status)
  assert.equal(response.headers.get('cache-control'), 'no-store')
  assert.deepEqual(await response.json(), { error })
}

for (const [method, path, query, status] of [
  ['GET', point, '', 200],
  ['GET', '/api/forecast', 'lat=45&lon=-72&elevation=314&timezone=America%2FDenver&resortId=alta&pointId=alta-base', 422],
  ['GET', '/api/location', 'lat=45&lon=-72', 200],
  ['GET', regions, '', 503],
] as const) test(`forwards ${method} ${path} with the route's query and headers`, async t => {
  const { env, request, upstream } = setup(t)
  const raw = '{  "result": true }\n'
  const type = 'application/json; charset=utf-8'
  upstream.mock.mockImplementation(async () => new Response(raw, { status, headers: { 'content-type': type, 'set-cookie': 'private=1', 'cache-control': 'public' } }))
  const timeout = t.mock.method(AbortSignal, 'timeout')
  const extra = ['lat=3', 'lon=4', 'elevation=9', 'timezone=UTC', 'resortId=x', 'pointId=x'].filter(p => !query.includes(p.split('=')[0] + '='))
  const response = await request(path + '?' + [query, ...extra, 'debug=1'].filter(Boolean).join('&'), method, {
    cookie: 'private=1', authorization: 'Bearer private', 'cf-access-client-secret': 'forged', 'accept-language': 'en-US,en;q=0.9',
  })
  assert.equal(response.status, status)
  assert.equal(await response.text(), raw)
  assert.deepEqual(Object.fromEntries(response.headers), { 'cache-control': 'no-store', 'content-type': type })
  assert.deepEqual(env.WEATHER_LIMIT.limit.mock.calls[0].arguments, [{ key: '192.0.2.1' }])
  assert.equal(upstream.mock.callCount(), 1)
  const [url, init] = upstream.mock.calls[0].arguments
  assert.equal(String(url), env.BACKEND_ORIGIN + path + (query ? '?' + query : ''))
  assert.equal(init.method, method)
  assert.equal(init.redirect, 'manual')
  assert.equal(init.body, undefined)
  assert.deepEqual(timeout.mock.calls[0].arguments, [25000])
  assert.equal(init.signal, timeout.mock.calls[0].result)
  assert.deepEqual(Object.fromEntries(new Headers(init.headers)), { 'accept-language': 'en-US,en;q=0.9', 'cf-access-client-id': 'client', 'cf-access-client-secret': 'secret' })
})

test('hourly forecasts are opt-in and have a separate fallback entry', async t => {
  const { upstream, request, cache } = setup(t)
  upstream.mock.mockImplementation(async () => Response.json(forecast))
  await request(point + '?hourly=1&debug=1&hourlyRange=invalid')
  await request(point + '?hourly=0&hourlyRange=full')
  await request(point + '?hourlyRange=full&hourly=1')
  await request('/api/forecast?lat=4&hourly=1&hourlyRange=full')
  await request('/api/location?lat=4&hourly=1&hourlyRange=full')
  assert.deepEqual(upstream.mock.calls.map(call => String(call.arguments[0])), [
    'https://backend.example' + point + '?hourly=1', 'https://backend.example' + point,
    'https://backend.example' + point + '?hourly=1&hourlyRange=full',
    'https://backend.example/api/forecast?lat=4&hourly=1&hourlyRange=full', 'https://backend.example/api/location?lat=4',
  ])
  const keys = cache.put.mock.calls.map(call => call.arguments[0].url)
  assert.equal(new Set(keys).size, 3)
  upstream.mock.mockImplementation(async () => new Response(null, { status: 503 }))
  await request(point + '?hourly=1&hourlyRange=full')
  assert.equal(cache.match.mock.calls[0].arguments[0].url, keys[2])
})

test('unknown points and removed routes never reach the backend', async t => {
  const { env, upstream, request } = setup(t)
  assert.equal((await request('/api/forecast/unknown')).status, 404)
  for (const method of ['GET', 'POST']) for (const route of ['forecast-snapshots', 'forecast-accuracy']) assert.equal((await request(`/api/${route}/alta-base`, method)).status, 404)
  assert.equal((await request(point, 'POST')).status, 404)
  assert.equal(upstream.mock.callCount(), 0)
  assert.equal(env.WEATHER_LIMIT.limit.mock.callCount(), 0)
  assert.equal(env.DB.prepare.mock.callCount(), 0)
})

test('rate limits reject forwarding before fetch or cache lookup', async t => {
  const { env, request, upstream, cache } = setup(t)
  env.WEATHER_LIMIT.limit.mock.mockImplementation(() => ({ success: false }))
  await checkError(await request(point), 429, 'Too many requests. Please try again later.')
  await checkError(await request('/api/location', 'GET', { 'accept-language': 'zh' }), 429, '请求过于频繁，请稍后重试。')
  assert.equal(upstream.mock.callCount(), 0)
  assert.equal(cache.match.mock.callCount(), 0)
})

test('access errors log the status and bypass cached forecasts', async t => {
  const { request, upstream, error, cache } = setup(t)
  for (const status of [301, 302, 307, 401, 403]) {
    upstream.mock.mockImplementation(async () => new Response(null, { status }))
    await checkError(await request(point), 502, unavailable)
    assert.deepEqual(error.mock.calls.at(-1)?.arguments, [JSON.stringify({ event: 'backend_auth', status })])
  }
  assert.equal(cache.match.mock.callCount(), 0)
})

test('timeout and network errors use localized errors or a fresh catalog forecast', async t => {
  const { request, upstream, error, cache } = setup(t)
  for (const [name, status] of [['TimeoutError', 504], ['TypeError', 502]] as const) {
    upstream.mock.mockImplementation(async () => { throw new DOMException('connection failed', name) })
    cache.match.mock.mockImplementation(async () => undefined)
    await checkError(await request(point), status, unavailable)
    await checkError(await request(point, 'GET', { 'accept-language': 'zh' }), status, '天气服务暂不可用，请稍后重试。')
    cache.match.mock.mockImplementation(async () => Response.json(forecast))
    assert.deepEqual(await (await request(point)).json(), forecast)
  }
  assert.equal(error.mock.callCount(), 6)
})

test('catalog caches only fresh forecasts and rechecks age and local date on fallback', async t => {
  const { ctx, request, upstream, cache } = setup(t)
  const key = origin + '/__cache/forecast/alta-base?catalog=fixture-digest'
  const raw = JSON.stringify(forecast, null, 2)
  upstream.mock.mockImplementation(async () => new Response(raw, { headers: { 'content-type': 'application/json' } }))
  const response = await request(point)
  assert.equal(response.headers.get('cache-control'), 'no-store')
  assert.equal(await response.text(), raw)
  assert.equal(cache.put.mock.callCount(), 1)
  const [storedKey, copy] = cache.put.mock.calls[0].arguments
  assert.equal(storedKey.url, key)
  assert.equal(storedKey.method, 'GET')
  assert.deepEqual(Object.fromEntries(copy.headers), { 'cache-control': 'public, max-age=21600', 'content-type': 'application/json' })
  assert.equal(await copy.clone().text(), raw)
  assert.deepEqual(ctx.waitUntil.mock.calls[0].arguments, [cache.put.mock.calls[0].result])
  upstream.mock.mockImplementation(async () => new Response(null, { status: 503 }))
  cache.match.mock.mockImplementation(async () => copy)
  const fallback = await request(point)
  assert.equal(cache.match.mock.calls[0].arguments[0].url, key)
  assert.equal(fallback.status, 200)
  assert.equal(fallback.headers.get('cache-control'), 'no-store')
  assert.equal(await fallback.text(), raw)
  for (const stale of [{ ...forecast, fetched: new Date(now - 21600000).toISOString() }, { ...forecast, fetched: new Date(now - 21600001).toISOString() }, { ...forecast, dates: ['2026-11-26'] }]) {
    upstream.mock.mockImplementation(async () => Response.json(stale))
    assert.deepEqual(await (await request(point)).json(), stale)
    assert.equal(cache.put.mock.callCount(), 1)
    upstream.mock.mockImplementation(async () => new Response(null, { status: 500 }))
    cache.match.mock.mockImplementation(async () => Response.json(stale))
    await checkError(await request(point), 502, unavailable)
  }
  cache.match.mock.mockImplementation(async () => { throw new Error('cache unavailable') })
  await checkError(await request(point), 502, unavailable)
})

test('tracked points require the bearer secret and expand distinct catalog favorites and compared resorts', async t => {
  const { env, db, request } = setup(t)
  Object.defineProperty(crypto.subtle, 'timingSafeEqual', { value: timingSafeEqual, configurable: true })
  t.after(() => Reflect.deleteProperty(crypto.subtle, 'timingSafeEqual'))
  const path = '/internal/tracked-points'
  for (const [method, authorization, secret, status] of [
    ['POST', 'Bearer worker-secret', 'worker-secret', 405], ['GET', 'Bearer worker-secret', '', 503],
    ['GET', '', 'worker-secret', 401], ['GET', 'Bearer worker-secrex', 'worker-secret', 401], ['GET', 'worker-secret', 'worker-secret', 401],
  ] as const) {
    env.WORKER_SECRET = secret
    const response = await request(path, method, { authorization })
    assert.equal(response.status, status)
    assert.equal(response.headers.get('cache-control'), 'no-store')
  }
  assert.equal(env.DB.prepare.mock.callCount(), 0)
  db.all.mock.mockImplementation(() => ({ results: ['stowe', 'custom-1', 'alta', 'stowe', 'constructor'].map(resort_id => ({ resort_id })) }))
  const response = await request(path, 'GET', { authorization: 'Bearer worker-secret' })
  assert.equal(response.status, 200)
  assert.deepEqual(await response.json(), { catalog: 'fixture-digest', points: ['alta-base', 'alta-top', 'stowe-base'] })
  assert.equal(response.headers.get('cache-control'), 'no-store')
  assert.deepEqual(env.DB.prepare.mock.calls[0].arguments, ['SELECT resort_id FROM user_favorites UNION SELECT value FROM user_settings, json_each(user_settings.compare)'])
})

test('Station observation routes forward to the backend', async t => {
  const { request, upstream } = setup(t)
  const alta = [{ stationTriplet: '1308:UT:SNTL', data: [] }]
  upstream.mock.mockImplementation(async () => Response.json(alta))
  const response = await request('/api/observations/alta')
  assert.equal(response.status, 200)
  assert.deepEqual(await response.json(), alta)
  assert.equal(String(upstream.mock.calls[0].arguments[0]), 'https://backend.example/api/observations/alta')
  await request('/api/observations/stowe')
  assert.equal(String(upstream.mock.calls[1].arguments[0]), 'https://backend.example/api/observations/stowe')
  assert.equal((await request('/api/observations/whistler')).status, 404)
  assert.equal((await request('/api/observations/alta', 'POST')).status, 404)
  assert.equal(upstream.mock.callCount(), 2)
})
