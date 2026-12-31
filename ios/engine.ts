import { liftHours } from './liftHours.ts'
import { resorts, queryBlockReason, searchResorts } from '../src/catalog.ts'
import { parseCoordinates } from '../src/customLocations.ts'
import { defaultFavorites } from '../src/favorites.ts'
import { compass, observationStations, parseObservations } from '../src/observations.ts'
import { snowGrade, snowQuality } from '../src/snowQuality.ts'
import { models, snowAgreement, value, weighted, type DailySeries, type ForecastPayload, type PeriodSeries } from '../src/weather.ts'

export function catalog() {
  return JSON.stringify({
    defaults: defaultFavorites,
    places: resorts.map(r => ({
      id: r.id, name: r.name, timezone: r.timezone, country: r.country,
      region: r.region.split(' · ').slice(0, -1).join(', '),
      station: observationStations[r.id]?.provider,
      points: r.points.filter(p => !queryBlockReason(r, p)).map(p => ({
        id: p.id, kind: p.kind, elevation: p.elevation.value, ...p.coordinates.value,
      })),
    })).filter(r => r.points.length),
  })
}

export function search(input: string) {
  return JSON.stringify({ ids: searchResorts(input, resorts).map(r => r.id), coordinates: parseCoordinates(input) })
}

function snowCycles(series: DailySeries, periods: PeriodSeries): DailySeries {
  const pairs = series.dates.map(date => {
    const day = periods.periods.findIndex(p => p.date === date && p.part === 'day')
    const night = periods.periods.findIndex(p => p.date === date && p.part === 'night')
    return day >= 0 && night >= 0 && periods.periods[day].end === periods.periods[night].start ? [day, night] : null
  })
  const daily: DailySeries['daily'] = {}
  for (const model of models) {
    for (const field of ['snowfall_sum', 'wet_snowfall_sum', 'rain_sum']) {
      const key = `${field}_${model.id}`
      const values = periods.daily[key]
      if (!values) continue
      daily[key] = pairs.map(pair => {
        if (!pair) return null
        const day = values[pair[0]], night = values[pair[1]]
        return day == null || night == null ? null : day + night
      })
    }
  }
  return { ...series, daily }
}

function windFrom(series: DailySeries, i: number) {
  const u = value(series, 'wind_u_10m_mean', weighted.id, i)
  const v = value(series, 'wind_v_10m_mean', weighted.id, i)
  if (u === null || v === null || Math.hypot(u, v) < 1e-6) return null
  const degrees = Math.atan2(-u, -v) * 180 / Math.PI
  return compass[Math.round((degrees + 360) / 22.5) % 16]
}

function summary(series: DailySeries, i: number, snowSeries = series) {
  const blend = (field: string) => value(series, field, weighted.id, i)
  const weatherGrade = snowQuality(series, i).grade
  const weatherSnow = blend('snowfall_sum')
  return {
    weatherGrade, weatherSnow, low: blend('temperature_2m_min'), high: blend('temperature_2m_max'),
    gust: blend('wind_gusts_10m_max'), windFrom: windFrom(series, i),
    cloud: blend('cloud_cover_mean'), rain: blend('rain_sum'),
    freezingLow: blend('freezing_level_height_min'), freezingHigh: blend('freezing_level_height_max'),
    snow: snowSeries === series ? weatherSnow : value(snowSeries, 'snowfall_sum', weighted.id, i),
    grade: snowSeries === series ? weatherGrade : snowQuality(snowSeries, i).grade,
    agreement: snowAgreement(snowSeries, i)?.level,
    models: models.flatMap(m => {
      const snow = value(snowSeries, 'snowfall_sum', m.id, i)
      return snow === null ? [] : [{ name: m.name, snow }]
    }),
  }
}

type HourlyFields = { time: number[]; fields: DailySeries['daily'] }

const hour = 3_600_000

function hourlyData({ time, fields }: HourlyFields) {
  const series = { dates: time.map(String), daily: fields }
  const interval = (i: number, start: number, end: number) => {
    const blend = (field: string) => value(series, field, weighted.id, i)
    const amount = (field: string) => {
      const n = blend(field)
      return n === null ? null : n * ((end - start) / hour)
    }
    const snow = amount('snowfall_sum')
    const rain = amount('rain_sum')
    return {
      start, end, temperature: blend('temperature_2m_min'), snow, rain,
      grade: snowGrade(snow, rain, amount('wet_snowfall_sum')),
      gust: blend('wind_gusts_10m_max'), windFrom: windFrom(series, i), cloud: blend('cloud_cover_mean'),
    }
  }
  return { time, fields, interval, hours: time.map((start, i) => interval(i, start, start + hour)) }
}

function resortPeriods(original: PeriodSeries, resort: string, hourly: ReturnType<typeof hourlyData>) {
  const indices = new Map(hourly.time.map((t, i) => [t, i]))
  const windows = original.periods.map(p => {
    const today = liftHours(resort, p.date)
    const nextDate = new Date(Date.parse(p.date) + 24 * hour).toISOString().slice(0, 10)
    const tomorrow = p.part === 'night' ? liftHours(resort, nextDate) : undefined
    if (!today && !tomorrow) return
    const start = p.start + (p.part === 'day' ? (today?.open ?? 6) - 6 : (today?.close ?? 18) - 18) * hour
    const end = p.end + (p.part === 'day' ? (today?.close ?? 18) - 18 : (tomorrow?.open ?? 6) - 6) * hour
    const slots = []
    const edges = []
    for (let t = Math.floor(start / hour) * hour; t < end; t += hour) {
      const from = Math.max(start, t), until = Math.min(end, t + hour)
      const i = indices.get(t)
      const weight = (until - from) / hour
      slots.push({ i, weight })
      if (weight < 1 && i !== undefined) edges.push(hourly.interval(i, from, until))
    }
    return { slots, period: { ...p, start, end, hours: (end - start) / hour, source: today?.source, edges } }
  })
  if (!windows.some(Boolean)) return original
  const daily: DailySeries['daily'] = {}
  for (const model of models) {
    for (const field of ['snowfall_sum', 'wet_snowfall_sum', 'rain_sum', 'temperature_2m_min', 'temperature_2m_max',
      'wind_gusts_10m_max', 'cloud_cover_mean', 'wind_u_10m_mean', 'wind_v_10m_mean',
      'freezing_level_height_min', 'freezing_level_height_max']) {
      const key = `${field}_${model.id}`
      const input = field === 'temperature_2m_max' || field === 'freezing_level_height_max' ? field.replace('_max', '_min') : field
      const values = hourly.fields[`${input}_${model.id}`]
      if (!values && !original.daily[key]) continue
      daily[key] = windows.map((window, j) => {
        if (!window) return original.daily[key]?.[j] ?? null
        let result = field.endsWith('_min') ? Infinity : field.endsWith('_max') ? -Infinity : 0
        for (const { i, weight } of window.slots) {
          const n = i === undefined ? null : values?.[i]
          if (n == null) return null
          if (field.endsWith('_min')) result = Math.min(result, n)
          else if (field.endsWith('_max')) result = Math.max(result, n)
          else result += n * weight
        }
        return field.endsWith('_mean') ? result / window.period.hours : result
      })
    }
  }
  return { ...original, daily, periods: original.periods.map((p, i) => windows[i]?.period ?? p) }
}

export function forecast(json: string, point: string, timezone: string) {
  const f: ForecastPayload & { hourly?: HourlyFields } = JSON.parse(json)
  if (f.query.pointId !== point || f.timezone !== timezone || f.extended.dates.length !== 15 ||
      f.dates[0] !== f.extended.dates[0] || !Number.isFinite(Date.parse(f.fetched))) throw Error('Invalid forecast')
  const hourly = hourlyData(f.hourly ?? { time: [], fields: {} })
  const periods = resortPeriods(f.periods, f.query.resortId, hourly)
  const days = (series: DailySeries) => {
    const cycles = snowCycles(series, periods)
    return series.dates.map((date, i) => ({ date, weather: summary(series, i, cycles) }))
  }
  return JSON.stringify({
    fetched: Date.parse(f.fetched), timezone,
    past: days(f.past), days: days(f.extended), hours: hourly.hours,
    periods: periods.periods.map((p, i) => ({ ...p, weather: summary(periods, i) })),
  })
}

export function station(json: string, resortID: string, now: number) {
  const source = observationStations[resortID]!
  const { newSnow, depth, tempC, windKmh } = parseObservations(source, JSON.parse(json), now)
  return JSON.stringify({ newSnow, depth, tempC, windKmh, maxAgeHours: source.maxAgeHours })
}
