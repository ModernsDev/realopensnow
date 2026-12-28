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

function hours({ time, fields }: HourlyFields) {
  const series = { dates: time.map(String), daily: fields }
  return time.map((start, i) => {
    const blend = (field: string) => value(series, field, weighted.id, i)
    const snow = blend('snowfall_sum')
    const rain = blend('rain_sum')
    return {
      start, temperature: blend('temperature_2m_min'), snow, rain,
      grade: snowGrade(snow, rain, blend('wet_snowfall_sum')),
      gust: blend('wind_gusts_10m_max'), windFrom: windFrom(series, i), cloud: blend('cloud_cover_mean'),
    }
  })
}

export function forecast(json: string, point: string, timezone: string) {
  const f: ForecastPayload & { hourly?: HourlyFields } = JSON.parse(json)
  if (f.query.pointId !== point || f.timezone !== timezone || f.extended.dates.length !== 15 ||
      f.dates[0] !== f.extended.dates[0] || !Number.isFinite(Date.parse(f.fetched))) throw Error('Invalid forecast')
  const days = (series: DailySeries) => {
    const cycles = snowCycles(series, f.periods)
    return series.dates.map((date, i) => ({ date, weather: summary(series, i, cycles) }))
  }
  return JSON.stringify({
    fetched: Date.parse(f.fetched), timezone,
    past: days(f.past), days: days(f.extended), hours: f.hourly ? hours(f.hourly) : [],
    periods: f.periods.periods.map((p, i) => ({ ...p, weather: summary(f.periods, i) })),
  })
}

export function station(json: string, resortID: string, now: number) {
  const source = observationStations[resortID]!
  const { newSnow, depth, tempC, windKmh } = parseObservations(source, JSON.parse(json), now)
  return JSON.stringify({ newSnow, depth, tempC, windKmh, maxAgeHours: source.maxAgeHours })
}
