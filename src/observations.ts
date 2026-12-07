import { t } from './i18n.ts'
import { localDate } from './weather.ts'
import { useEffect, useState } from 'react'
const hour = 60 * 60 * 1000
const stationOffset = '-08:00'
const snotelNoiseInches = 2
const japanOffset = '+09:00'
const amedas = 'https://www.jma.go.jp/bosai/amedas/data'

type Station = {
  triplet?: string
  path?: string
  timezone?: string
  provider: 'snotel' | 'amedas' | 'cocorahs'
  maxAgeHours: number
}

function snotel(stationNumber: number, resort: string): Station {
  return { provider: 'snotel', maxAgeHours: 3, triplet: `${stationNumber}:UT:SNTL`, path: `/api/observations/${resort}`, timezone: 'America/Denver' }
}

export const observationStations: Record<string, Station | undefined> = {
  alta: snotel(1308, 'alta'),
  snowbird: snotel(766, 'snowbird'),
  niseko: {
    provider: 'amedas',
    maxAgeHours: 3,
  },
  stowe: {
    provider: 'cocorahs',
    maxAgeHours: 30,
  },
}

type Reading = { cm: number; observedAt: number; trace?: true }
type Measure = { value: number; observedAt: number }
type Readings = { newSnow: Reading | null; depth: Reading | null; tempC: Measure | null; windKmh: Measure | null }
export type Observed = Readings & { daily: Record<string, number> }
type AwdbSeries = {
  stationElement: { elementCode: string; ordinal: number; durationName: string; storedUnitCode: string; derivedData: boolean }
  values: { date: string; value: number | null; qcFlag: string }[]
}

export const expiredObservation = (reading: { observedAt: number }, now: number, maxAgeHours = 3) => now - reading.observedAt >= maxAgeHours * hour

function recentIndex(times: number[], now: number) {
  return times.reduce((latest, time, index) => time <= now && (latest === -1 || time > times[latest]) ? index : latest, -1)
}

function measure(value: unknown, observedAt: number, convert: (n: number) => number): Measure | null {
  return typeof value === 'number' && Number.isFinite(value) ? { value: convert(value), observedAt } : null
}

function reading(value: unknown, observedAt: number, cmPerUnit: number): Reading | null {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? { cm: value * cmPerUnit, observedAt } : null
}

function awdbSeries(payload: unknown, triplet: string, now: number) {
  if (!Array.isArray(payload)) throw new Error(t('AWDB 返回格式异常', 'AWDB returned an unexpected format'))
  const station = (payload as { stationTriplet: string; data: AwdbSeries[] }[]).find(item => item?.stationTriplet === triplet)
  return (code: string, unit: string) => {
    const values = station?.data.find(({ stationElement: e }) =>
      e.elementCode === code && e.ordinal === 1 && e.durationName === 'HOURLY' && e.storedUnitCode === unit && !e.derivedData)?.values ?? []
    const times = values.map(({ date }) => Date.parse(date.replace(' ', 'T') + ':00' + stationOffset))
    return { values, times, index: recentIndex(times, now) }
  }
}

export function awdbDaily(payload: unknown, triplet: string, timezone: string, now: number): Record<string, number> {
  const { values, times } = awdbSeries(payload, triplet, now)('SNWD', 'in')
  const last = new Map<string, number>()
  values.forEach(({ value, qcFlag }, i) => {
    if (qcFlag === 'V' && typeof value === 'number' && value >= 0 && times[i] <= now) last.set(localDate(times[i], timezone), value)
  })
  const daily: Record<string, number> = {}
  for (const [date, end] of last) {
    const base = last.get(new Date(Date.parse(`${date}T12:00:00Z`) - 24 * hour).toISOString().slice(0, 10))
    if (base === undefined) continue
    const gain = end - base
    daily[date] = gain >= snotelNoiseInches ? gain * 2.54 : 0
  }
  return daily
}

export function awdbReadings(payload: unknown, triplet: string, now: number): Readings {
  const series = awdbSeries(payload, triplet, now)
  const latestMeasure = (code: string, unit: string, convert: (n: number) => number) => {
    const { values, times, index } = series(code, unit)
    return values[index]?.qcFlag === 'V' ? measure(values[index].value, times[index], convert) : null
  }
  const tempC = latestMeasure('TOBS', 'degF', f => (f - 32) * 5 / 9)
  const windKmh = latestMeasure('WSPDV', 'mph', mph => mph * 1.609344)
  const { values, times, index } = series('SNWD', 'in')
  const latest = values[index]
  if (latest?.qcFlag !== 'V') return { newSnow: null, depth: null, tempC, windKmh }
  const depth = reading(latest.value, times[index], 2.54)
  const start = times[index] - 24 * hour
  const baseIndex = recentIndex(times.map((time, i) => values[i].qcFlag === 'V' && time >= start - 3 * hour ? time : Infinity), start)
  const base = values[baseIndex]?.value
  const increase = depth && typeof base === 'number' && base >= 0 ? latest.value! - base : null
  return { newSnow: increase === null ? null : reading(increase >= snotelNoiseInches ? increase : 0, times[index], 2.54), depth, tempC, windKmh }
}

export function amedasReadings(payload: unknown, now: number): Readings {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) throw new Error(t('AMeDAS 返回格式异常', 'AMeDAS returned an unexpected format'))
  const rows = Object.entries(payload).filter(([key]) => /^\d{10}0000$/.test(key))
  const times = rows.map(([key]) => Date.parse(key.replace(/^(\d{4})(\d\d)(\d\d)(\d\d)0000$/, '$1-$2-$3T$4:00:00') + japanOffset))
  const index = recentIndex(times, now)
  const latest = rows[index]?.[1]
  return {
    newSnow: latest?.snow24h?.[1] === 0 ? reading(latest.snow24h[0], times[index], 1) : null,
    depth: latest?.snow?.[1] === 0 ? reading(latest.snow[0], times[index], 1) : null,
    tempC: latest?.temp?.[1] === 0 ? measure(latest.temp[0], times[index], c => c) : null,
    windKmh: latest?.wind?.[1] === 0 ? measure(latest.wind[0], times[index], ms => ms * 3.6) : null,
  }
}

type DailyReading = {
  obsDateTime: string
  depthOfSnowfall: number | null
  depthOfSnowfallIsTrace: boolean
  depthOfSnowOnGround: number | null
  depthOfSnowOnGroundIsTrace: boolean
}

const vermontOffset = new Intl.DateTimeFormat('en', { timeZone: 'America/New_York', timeZoneName: 'longOffset' })

export function cocorahsReadings(payload: DailyReading | null, now: number): Readings {
  if (payload === null) return { newSnow: null, depth: null, tempC: null, windKmh: null }

  const wallTime = payload.obsDateTime?.slice(0, 19)
  const tentative = Date.parse(wallTime + 'Z')
  if (!Number.isFinite(tentative)) throw new Error(t('CoCoRaHS 时间格式异常', 'CoCoRaHS returned an unexpected time format'))
  const offsetAt = (time: number) => vermontOffset.formatToParts(time).find(part => part.type === 'timeZoneName')!.value.slice(3)
  const observedAt = Date.parse(wallTime + offsetAt(Date.parse(wallTime + offsetAt(tentative))))
  if (observedAt > now) return { newSnow: null, depth: null, tempC: null, windKmh: null }

  const depthReading = (value: number | null, trace: boolean) =>
    trace ? { cm: 0, trace: true as const, observedAt } : reading(value, observedAt, 2.54)
  return {
    newSnow: depthReading(payload.depthOfSnowfall, payload.depthOfSnowfallIsTrace),
    depth: depthReading(payload.depthOfSnowOnGround, payload.depthOfSnowOnGroundIsTrace),
    tempC: null,
    windKmh: null,
  }
}

async function response(url: string, signal: AbortSignal) {
  const result = await fetch(url, { signal })
  if (!result.ok) throw new Error(t(`数据源返回 HTTP ${result.status}`, `Data source returned HTTP ${result.status}`))
  return result
}

export async function getObservations(station: Station, signal: AbortSignal, now = Date.now()): Promise<Observed> {
  const requestSignal = AbortSignal.any([signal, AbortSignal.timeout(10000)])
  if (station.triplet) {
    const payload = await (await response(station.path!, requestSignal)).json()
    return { ...awdbReadings(payload, station.triplet, now), daily: awdbDaily(payload, station.triplet, station.timezone!, now) }
  }
  if (station.provider === 'cocorahs') {
    const result = await response('/api/observations/stowe', requestSignal)
    return { ...cocorahsReadings(await result.json(), now), daily: {} }
  }
  const latest = (await (await response(`${amedas}/latest_time.txt`, requestSignal)).text()).trim()
  if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\+09:00$/.test(latest)) throw new Error(t('AMeDAS 时间格式异常', 'AMeDAS returned an unexpected time format'))
  const day = latest.slice(0, 10).replaceAll('-', '')
  const block = String(Math.floor(Number(latest.slice(11, 13)) / 3) * 3).padStart(2, '0')
  const result = await response(`${amedas}/point/16217/${day}_${block}.json`, requestSignal)
  return { ...amedasReadings(await result.json(), now), daily: {} }
}

export type ObservationResult = { readings: Observed } | { error: string }

export function useObservations(resortId: string) {
  const station = observationStations[resortId]
  const [state, setState] = useState<{ id: string; result: ObservationResult }>()
  useEffect(() => {
    if (!station) return
    const controller = new AbortController()
    getObservations(station, controller.signal).then(readings => {
      if (!controller.signal.aborted) setState({ id: resortId, result: { readings } })
    }).catch((error: Error) => {
      if (!controller.signal.aborted) setState({ id: resortId, result: { error: error.name === 'TimeoutError' ? t('请求超时', 'Request timed out') : error.message } })
    })
    return () => controller.abort()
  }, [station, resortId])
  return state?.id === resortId ? state.result : undefined
}
