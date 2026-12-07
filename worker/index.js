import { assets, points } from './generated.js'
import { stoweObservationPath, stoweObservations } from './stowe-observations.mjs'
import { refreshSnotel, snotelObservations, snotelStations } from './snotel-observations.mjs'
import { auth, me } from './accounts.mjs'
import { forwardWeather, trackedPoints } from './backend.mjs'

function api(request, env, ctx, url) {
  const get = request.method === 'GET'
  const forward = (params = [], forecastPoint) => forwardWeather(request, env, ctx, url, params, forecastPoint)
  if (get && url.pathname === '/api/forecast') return forward(['lat', 'lon', 'elevation', 'timezone', 'resortId', 'pointId'])
  if (get && url.pathname === '/api/location') return forward(['lat', 'lon'])
  if (get && url.pathname === '/api/regions/north-america') return forward()
  const [, , route, point] = url.pathname.split('/')
  if (!points.has(point) || url.pathname !== `/api/${route}/${point}`) return new Response(null, { status: 404 })
  if (get && route === 'forecast') return forward([], point)
  return new Response(null, { status: 404 })
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url)
    if (url.pathname === '/internal/tracked-points') return trackedPoints(request, env)
    if (url.pathname === stoweObservationPath) {
      if (request.method !== 'GET') return new Response(null, { status: 405 })
      return stoweObservations()
    }
    const [, observations] = url.pathname.match(/^\/api\/observations\/(\w+)$/) ?? []
    if (Object.hasOwn(snotelStations, observations ?? '')) {
      if (request.method !== 'GET') return new Response(null, { status: 405 })
      return snotelObservations(env, observations)
    }
    if (url.pathname.startsWith('/api/auth/')) return auth(env, url.origin).handler(request)
    if (url.pathname === '/api/me') return me(request, env, url)
    if (url.pathname.startsWith('/api/')) return api(request, env, ctx, url)
    if (request.method !== 'GET' && request.method !== 'HEAD') return new Response(null, { status: 405 })
    const asset = assets.get(url.pathname)
    if (!asset) return new Response('Not found', { status: 404 })
    const [type, base64] = asset
    return new Response(request.method === 'HEAD' ? null : Uint8Array.from(atob(base64), character => character.charCodeAt(0)), {
      headers: {
        'content-type': type,
        'cache-control': url.pathname.startsWith('/assets/') ? 'public, max-age=31536000, immutable' : 'private, no-cache',
        'x-content-type-options': 'nosniff',
      },
    })
  },
  async scheduled(controller, env, ctx) {
    ctx.waitUntil(refreshSnotel(env, controller.scheduledTime))
  },
}
