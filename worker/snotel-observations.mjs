const awdb = 'https://wcc.sc.egov.usda.gov/awdbRestApi/services/v1/data'
const hour = 3600000
export const snotelStations = { alta: '1308:UT:SNTL', snowbird: '766:UT:SNTL' }

export async function refreshSnotel(env, now = Date.now()) {
  const localDay = offset => new Date(now - 8 * hour + offset * 24 * hour).toISOString().slice(0, 10)
  const triplets = Object.values(snotelStations)
  const params = new URLSearchParams({
    stationTriplets: triplets.join(','), elements: 'SNWD,TOBS,WSPDV', duration: 'HOURLY', periodRef: 'END',
    beginDate: localDay(-2), endDate: localDay(1), centralTendencyType: 'NONE', returnFlags: 'true',
  })
  const response = await fetch(`${awdb}?${params}`, { headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(25000) })
  if (!response.ok) throw new Error(`AWDB HTTP ${response.status}`)
  const payload = await response.json()
  if (!Array.isArray(payload)) throw new Error('AWDB returned an unexpected format')
  const stations = payload.filter(item => triplets.includes(item?.stationTriplet) && Array.isArray(item.data))
  if (!stations.length) throw new Error('AWDB returned no stations')
  await env.DB.batch(stations.map(item => env.DB.prepare(
    'INSERT INTO station_observations (station, payload, fetched_at) VALUES (?, ?, ?) ON CONFLICT (station) DO UPDATE SET payload = excluded.payload, fetched_at = excluded.fetched_at',
  ).bind(item.stationTriplet, JSON.stringify(item), now)))
}

export async function snotelObservations(env, resort) {
  const row = await env.DB.prepare('SELECT payload FROM station_observations WHERE station = ?').bind(snotelStations[resort]).first()
  if (!row) return Response.json(null, { status: 503, headers: { 'cache-control': 'no-store' } })
  return new Response(`[${row.payload}]`, { headers: { 'content-type': 'application/json', 'cache-control': 'public, max-age=300' } })
}
