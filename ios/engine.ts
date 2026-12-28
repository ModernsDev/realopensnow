import { resorts, queryBlockReason, searchResorts } from '../src/catalog.ts'
import { parseCoordinates } from '../src/customLocations.ts'
import { defaultFavorites } from '../src/favorites.ts'
import { observationStations, parseObservations } from '../src/observations.ts'
import { snowQuality } from '../src/snowQuality.ts'
import { models, snowAgreement, value, weighted, type DailySeries, type ForecastPayload } from '../src/weather.ts'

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

function summary(series: DailySeries, i: number) {
  const blend = (field: string) => value(series, field, weighted.id, i)
  return {
    snow: blend('snowfall_sum'), low: blend('temperature_2m_min'), high: blend('temperature_2m_max'),
    gust: blend('wind_gusts_10m_max'), cloud: blend('cloud_cover_mean'), rain: blend('rain_sum'),
    freezingLow: blend('freezing_level_height_min'), freezingHigh: blend('freezing_level_height_max'),
    grade: snowQuality(series, i).grade, agreement: snowAgreement(series, i)?.level,
    models: models.flatMap(m => {
      const snow = value(series, 'snowfall_sum', m.id, i)
      return snow === null ? [] : [{ name: m.name, snow }]
    }),
  }
}

type HourlyFields = { time: number[]; fields: DailySeries['daily'] }

function hours({ time, fields }: HourlyFields) {
  const series = { dates: time.map(String), daily: fields }
  return time.map((start, i) => ({
    start,
    temperature: value(series, 'temperature_2m_min', weighted.id, i),
    snow: value(series, 'snowfall_sum', weighted.id, i),
    rain: value(series, 'rain_sum', weighted.id, i),
    gust: value(series, 'wind_gusts_10m_max', weighted.id, i),
    cloud: value(series, 'cloud_cover_mean', weighted.id, i),
  }))
}

export function forecast(json: string, point: string, timezone: string) {
  const f: ForecastPayload & { hourly?: HourlyFields } = JSON.parse(json)
  if (f.query.pointId !== point || f.timezone !== timezone || f.extended.dates.length !== 15 ||
      f.dates[0] !== f.extended.dates[0] || !Number.isFinite(Date.parse(f.fetched))) throw Error('Invalid forecast')
  const days = (series: DailySeries) => series.dates.map((date, i) => ({ date, weather: summary(series, i) }))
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
