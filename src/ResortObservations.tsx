import { t } from './i18n'
import type { ReactNode } from 'react'
import type { Resort } from './catalog'
import { expiredObservation, observationStations, type ObservationResult } from './observations'
import { snow } from './weather'
import { temp, wind, type Units } from './units'

export function Observations({ resort, result, units, now, children }: { resort: Resort; result: ObservationResult | undefined; units: Units; now: number; children?: ReactNode }) {
  const station = observationStations[resort.id]
  const readings = result && 'readings' in result ? result.readings : undefined
  const loading = station && !result
  const fresh = <T extends { observedAt: number }>(m: T | null | undefined) => m && !expiredObservation(m, now, station?.maxAgeHours) ? m : null
  const tempC = fresh(readings?.tempC), windKmh = fresh(readings?.windKmh)
  const weather = [
    tempC && `${t('气温', 'Temp')} ${temp(tempC.value, units)} ${units.temperature}`,
    windKmh && `${t('风速', 'Wind')} ${wind(windKmh.value, units)} ${units.wind}`,
  ].filter(Boolean)
  const rows = [
    { name: station?.provider === 'snotel' ? t('附近测站 24 小时积雪增量', 'Nearby station 24 h depth gain') : t('附近测站 24 小时新雪', 'Nearby station 24 h new snow'), reading: readings?.newSnow, note: weather },
    { name: t('附近测站积雪深度', 'Nearby station snow depth'), reading: readings?.depth },
  ]
  return <section className="catalog observation-section" aria-label={t('雪况', 'Conditions')}>
    <h3>{t('雪况', 'Conditions')}</h3>
    {result && 'error' in result && <p role="alert" className="error">{t('测站数据暂不可用', 'Station data unavailable')} · {result.error}</p>}
    <dl className="observation-readings">
      {children}
      {!resort.custom && rows.map(({ name, reading, note }) => <div key={name}>
        <dt>{name}</dt>
        <dd>{note?.length ? <span>{note.map(line => <span key={line}>{line}</span>)}</span> : null}{loading ? t('获取中…', 'Loading…') : reading ? <strong>{expiredObservation(reading, now, station?.maxAgeHours) ? t('已过期', 'Stale') : reading.trace ? t('微量', 'Trace') : `${snow(reading.cm, units.snow)} ${units.snow}`}</strong> : t('未知', 'Unknown')}</dd>
      </div>)}
    </dl>
  </section>
}
