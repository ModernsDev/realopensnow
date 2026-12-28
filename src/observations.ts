import { t } from './i18n.ts'
import { localDate } from './weather.ts'
import { useEffect, useState } from 'react'
const hour = 60 * 60 * 1000
const stationOffset = '-08:00'
const snotelNoiseInches = 2
const japanOffset = '+09:00'

type Station = {
  triplet?: string
  nws?: string
  path: string
  timezone?: string
  provider: 'snotel' | 'amedas' | 'cocorahs'
  maxAgeHours: number
}

function snotel(stationNumber: number, nws: string, resort: string): Station {
  return { provider: 'snotel', maxAgeHours: 3, triplet: `${stationNumber}:UT:SNTL`, nws, path: `/api/observations/${resort}`, timezone: 'America/Denver' }
}

export const observationStations: Record<string, Station | undefined> = {
  alta: snotel(1308, 'ALT', 'alta'),
  snowbird: snotel(766, 'HDP', 'snowbird'),
  niseko: { provider: 'amedas', maxAgeHours: 3, path: '/api/observations/niseko' },
  stowe: { provider: 'cocorahs', maxAgeHours: 30, path: '/api/observations/stowe' },
}

type Reading = { cm: number; observedAt: number; trace?: true }
type Measure = { value: number; observedAt: number }
type Readings = { newSnow: Reading | null; depth: Reading | null; tempC: Measure | null; windKmh: Measure | null }
export type DayTemp = { min: number; max: number }
export type DayWind = { kmh: number; from: string }
export type Observed = Readings & { daily: Record<string, number>; temps: Record<string, DayTemp>; winds: Record<string, DayWind> }
export const compass = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW']
type AwdbSeries = {
  stationElement: { elementCode: string; ordinal: number; durationName: string; storedUnitCode: string; derivedData: boolean }
  values: { date: string; value: number | null; qcFlag: string }[]
}

const previousDate = (date: string) => new Date(Date.parse(`${date}T12:00:00Z`) - 24 * hour).toISOString().slice(0, 10)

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
    const base = last.get(previousDate(date))
    if (base === undefined) continue
    const gain = end - base
    daily[date] = gain >= snotelNoiseInches ? gain * 2.54 : 0
  }
  return daily
}

export function awdbReadings(payload: unknown, triplet: string, now: number): Pick<Readings, 'newSnow' | 'depth'> {
  const { values, times, index } = awdbSeries(payload, triplet, now)('SNWD', 'in')
  const latest = values[index]
  if (latest?.qcFlag !== 'V') return { newSnow: null, depth: null }
  const depth = reading(latest.value, times[index], 2.54)
  const start = times[index] - 24 * hour
  const baseIndex = recentIndex(times.map((time, i) => values[i].qcFlag === 'V' && time >= start - 3 * hour ? time : Infinity), start)
  const base = values[baseIndex]?.value
  const increase = depth && typeof base === 'number' && base >= 0 ? latest.value! - base : null
  return { newSnow: increase === null ? null : reading(increase >= snotelNoiseInches ? increase : 0, times[index], 2.54), depth }
}

export type NwsObservation = { time: string; tempC: number | null; windKmh: number | null; gustKmh: number | null; directionDeg: number | null }
const nwsMinHours = 18

function nwsDays(observations: NwsObservation[], timezone: string, now: number, valid: (o: NwsObservation) => boolean) {
  const days = new Map<string, { list: NwsObservation[]; hours: Set<number> }>()
  for (const o of observations) {
    const time = Date.parse(o.time)
    if (time > now || !valid(o)) continue
    const date = localDate(time, timezone)
    const day = days.get(date) ?? { list: [], hours: new Set() }
    day.list.push(o)
    day.hours.add(Math.floor(time / hour))
    days.set(date, day)
  }
  return [...days].filter(([, { hours }]) => hours.size >= nwsMinHours).map(([date, { list }]) => [date, list] as const)
}

export function nwsReadings(observations: NwsObservation[], now: number): Pick<Readings, 'tempC' | 'windKmh'> {
  const latest = (pick: (o: NwsObservation) => number | null) => {
    const times = observations.map(o => pick(o) === null ? Infinity : Date.parse(o.time))
    const index = recentIndex(times, now)
    return index === -1 ? null : measure(pick(observations[index]), times[index], v => v)
  }
  return { tempC: latest(o => o.tempC), windKmh: latest(o => o.windKmh) }
}

export function nwsTemps(observations: NwsObservation[], timezone: string, now: number): Record<string, DayTemp> {
  return Object.fromEntries(nwsDays(observations, timezone, now, o => o.tempC !== null).map(([date, list]) => {
    const values = list.map(o => o.tempC!)
    return [date, { min: Math.min(...values), max: Math.max(...values) }]
  }))
}

export function nwsWinds(observations: NwsObservation[], timezone: string, now: number): Record<string, DayWind> {
  return Object.fromEntries(nwsDays(observations, timezone, now, o => (o.gustKmh ?? o.windKmh) !== null && o.directionDeg !== null).map(([date, list]) => {
    const peak = list.reduce((a, b) => (b.gustKmh ?? b.windKmh)! > (a.gustKmh ?? a.windKmh)! ? b : a)
    return [date, { kmh: (peak.gustKmh ?? peak.windKmh)!, from: compass[Math.round(peak.directionDeg! / 22.5) % 16] }]
  }))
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

type AmedasValue = [number | null, number]
export function amedasTemps(payload: Record<string, { maxTemp?: AmedasValue; minTemp?: AmedasValue }>): Record<string, DayTemp> {
  const temps: Record<string, DayTemp> = {}
  for (const [key, row] of Object.entries(payload)) {
    const midnight = /^(\d{4})(\d\d)(\d\d)000000$/.exec(key)
    const [max, maxFlag] = row.maxTemp ?? []
    const [min, minFlag] = row.minTemp ?? []
    if (midnight && maxFlag === 0 && minFlag === 0 && typeof max === 'number' && typeof min === 'number') temps[previousDate(`${midnight[1]}-${midnight[2]}-${midnight[3]}`)] = { min, max }
  }
  return temps
}

export function amedasWinds(payload: Record<string, { gust?: AmedasValue; gustDirection?: AmedasValue }>): Record<string, DayWind> {
  const winds: Record<string, DayWind> = {}
  for (const [key, row] of Object.entries(payload)) {
    const midnight = /^(\d{4})(\d\d)(\d\d)000000$/.exec(key)
    const [gust, gustFlag] = row.gust ?? []
    const [direction, directionFlag] = row.gustDirection ?? []
    if (midnight && gustFlag === 0 && directionFlag === 0 && typeof gust === 'number' && typeof direction === 'number' && direction >= 1 && direction <= 16)
      winds[previousDate(`${midnight[1]}-${midnight[2]}-${midnight[3]}`)] = { kmh: gust * 3.6, from: compass[direction % 16] }
  }
  return winds
}

export function amedasDaily(payload: Record<string, { snow24h?: [number | null, number] }>): Record<string, number> {
  const daily: Record<string, number> = {}
  for (const [key, row] of Object.entries(payload)) {
    const midnight = /^(\d{4})(\d\d)(\d\d)000000$/.exec(key)
    const [value, flag] = row.snow24h ?? []
    if (midnight && flag === 0 && typeof value === 'number' && value >= 0) daily[previousDate(`${midnight[1]}-${midnight[2]}-${midnight[3]}`)] = value
  }
  return daily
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

export function cocorahsDaily(rows: DailyReading[], now: number): Record<string, number> {
  const daily: Record<string, number> = {}
  for (const row of rows) {
    const { newSnow } = cocorahsReadings(row, now)
    if (newSnow) daily[previousDate(row.obsDateTime.slice(0, 10))] = newSnow.cm
  }
  return daily
}

async function response(url: string, signal: AbortSignal) {
  const result = await fetch(url, { signal })
  if (!result.ok) throw new Error(t(`数据源返回 HTTP ${result.status}`, `Data source returned HTTP ${result.status}`))
  return result
}

export async function getObservations(station: Station, signal: AbortSignal, now = Date.now()): Promise<Observed> {
  const payload = await (await response(station.path, AbortSignal.any([signal, AbortSignal.timeout(10000)]))).json()
  return parseObservations(station, payload, now)
}

export function parseObservations(station: Station, payload: unknown, now: number): Observed {
  if (!Array.isArray(payload)) throw new Error(t('观测数据格式异常', 'Observations returned an unexpected format'))
  if (station.triplet) {
    const nws: NwsObservation[] = payload.find((item: { station?: string }) => item?.station === station.nws)?.observations ?? []
    return {
      ...awdbReadings(payload, station.triplet, now), ...nwsReadings(nws, now),
      daily: awdbDaily(payload, station.triplet, station.timezone!, now),
      temps: nwsTemps(nws, station.timezone!, now), winds: nwsWinds(nws, station.timezone!, now),
    }
  }
  if (payload.length !== 1) throw new Error(t('观测数据格式异常', 'Observations returned an unexpected format'))
  const [stored] = payload
  if (station.provider === 'amedas') return { ...amedasReadings(stored, now), daily: amedasDaily(stored), temps: amedasTemps(stored), winds: amedasWinds(stored) }
  if (!Array.isArray(stored)) throw new Error(t('CoCoRaHS 返回格式异常', 'CoCoRaHS returned an unexpected format'))
  return { ...cocorahsReadings(stored[0] ?? null, now), daily: cocorahsDaily(stored, now), temps: {}, winds: {} }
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
