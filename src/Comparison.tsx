import { en, t } from './i18n'
import { useState, type CSSProperties } from 'react'
import { elevationLabel, type QueryPoint, type Resort } from './catalog'
import { temp, wind, type Units } from './units'
import { ascending, cell, sortRows, summarize, type Cell, type Metric, type SortKey } from './compareForecasts'
import { gradeColors, gradeOrder, gradeStyle, snowGrades } from './snowQuality'
import { ResortSearch } from './ResortSearch'
import { models, snow, weighted, weightLabel, type ForecastPayload, type Weights } from './weather'

export type Band = 'base' | 'mid' | 'top'
export type CompareRow = { resort: Resort; point: QueryPoint; data?: ForecastPayload; error?: string; loading: boolean }

const metrics: Record<Metric, { name: string; hint: string }> = {
  snow: { name: t('降雪', 'Snowfall'), hint: t('每日降雪量，合计列为窗口内总量。', 'Daily snowfall; the total column sums the window.') },
  powder: { name: t('早晨粉雪', 'Powder mornings'), hint: t('前一晚 18:00 至当天 06:00 的降雪，按各雪场当地时间。底色越深雪越多，色条表示雪质。', 'Snow from 6 pm to 6 am before each morning, local time. Darker cells mean more snow. The strip shows snow quality.') },
  quality: { name: t('雪质 / 雨', 'Quality / rain'), hint: t('按雪质着色，橙色是雨、紫色是湿雪；合计列为评分（极好 3、好 2、少量 1、湿雪 −1、雨 −2）。看山脚是否下雨就用这个。', 'Coloured by snow quality: orange is rain, purple is wet snow. The total is a score (excellent 3, good 2, light 1, wet −1, rain −2). Use it with Base to spot rain at the bottom.') },
  temp: { name: t('最高温', 'High temp'), hint: t('每日最高气温，蓝色低于 0°、红色高于 0°；合计列为均值，默认最冷排前。', 'Daily high; blue below freezing, red above. The total is the mean, coldest first.') },
  wind: { name: t('阵风', 'Gusts'), hint: t('每日最大阵风，合计列为窗口内最大值，默认最平静排前；60 km/h 以上缆车常停。', 'Daily max gust; the total is the window maximum, calmest first. Lifts often hold above 60 km/h.') },
}
const windows = {
  next3: [t('未来 3 天', 'Next 3 days'), 0, 2],
  next7: [t('未来 7 天', 'Next 7 days'), 0, 6],
  next14: [t('未来 14 天', 'Next 14 days'), 0, 13],
  past7: [t('过去 7 天', 'Past 7 days'), -7, -1],
  around: [t('前后一周', 'Past + next week'), -7, 6],
} as const
type Window = keyof typeof windows
const bands: Record<Band, string> = { base: t('山脚', 'Base'), mid: t('山腰', 'Mid'), top: t('山顶', 'Top') }
const weekday = new Intl.DateTimeFormat(en ? 'en-US' : 'zh-CN', { weekday: 'short' })
const mix = (color: string, share: number) => ({ background: `color-mix(in oklab, ${color} ${Math.round(share * 100)}%, #fff)`, color: share > .55 ? '#fff' : undefined })

function paint(metric: Metric, c: Cell): CSSProperties | undefined {
  if (metric === 'quality') return c.grade && gradeStyle(c.grade)
  const v = c.value
  if (v === null) return undefined
  if (metric === 'snow' || metric === 'powder') return v < .1 ? undefined : mix('#0e4591', Math.min(1, Math.sqrt(v / 30)))
  if (metric === 'temp') return mix(v < 0 ? '#1559b7' : '#c4502a', Math.min(.85, Math.abs(v) / 12))
  return mix('#5b3f8c', Math.min(1, v / 80))
}

function label(metric: Metric, c: Cell, units: Units) {
  if (c.value === null) {
    if (c.grade === 'rain') return t('雨', 'R')
    return c.grade === 'unknown' ? '—' : ''
  }
  if (metric === 'temp') return String(Math.round(Number(temp(c.value, units))))
  if (metric === 'wind') return String(Math.round(Number(wind(c.value, units))))
  if (c.value < .1) return metric === 'quality' && c.grade === 'rain' ? t('雨', 'R') : ''
  return snow(c.value, units.snow)
}

function describe(metric: Metric, c: Cell, units: Units) {
  const grade = c.grade ? ` · ${snowGrades[c.grade].name}` : ''
  if (c.value === null) return `${t('缺失', 'missing')}${grade}`
  if (metric === 'temp') return `${temp(c.low ?? null, units)} ${t('至', 'to')} ${temp(c.value, units)} ${units.temperature}`
  if (metric === 'wind') return `${wind(c.value, units)} ${units.wind}`
  return `${snow(c.value, units.snow)} ${units.snow}${grade}`
}

function summaryLabel(metric: Metric, n: number | null, units: Units) {
  if (n === null) return '—'
  if (metric === 'quality') return n > 0 ? `+${n}` : String(n)
  if (metric === 'temp') return `${Math.round(Number(temp(n, units)))}°`
  if (metric === 'wind') return String(Math.round(Number(wind(n, units))))
  return snow(n, units.snow)
}

export function Comparison({ rows, all, favorites, limit, band, setBand, onAdd, onRemove, onOpen, weights, hidden, model, setModel, units, now }: {
  rows: CompareRow[]
  all: Resort[]
  favorites: string[]
  limit: number
  band: Band
  setBand: (band: Band) => void
  onAdd: (ids: string[]) => void
  onRemove: (id: string) => void
  onOpen: (id: string) => void
  weights: Weights
  hidden: string[]
  model: string
  setModel: (model: string) => void
  units: Units
  now: number
}) {
  const [metric, setMetricState] = useState<Metric>('snow')
  const [range, setRange] = useState<Window>('next7')
  const [sort, setSort] = useState<{ key: SortKey; asc: boolean }>({ key: 'summary', asc: false })
  const setMetric = (m: Metric) => { setMetricState(m); setSort({ key: 'summary', asc: ascending[m] }) }
  const [, from, to] = windows[range]
  const offsets = Array.from({ length: to - from + 1 }, (_, i) => from + i)
  const ids = rows.map(r => r.resort.id)
  const missing = favorites.filter(id => !ids.includes(id))
  const computed = rows.map(row => {
    const cells = row.data ? offsets.map(o => cell(row.data!, metric, model, o)) : []
    return { ...row, cells, summary: row.data ? summarize(metric, cells) : null }
  })
  const sorted = sortRows(computed, metric, sort.key, sort.asc, offsets)
  const sortBy = (key: SortKey) => setSort(s => s.key === key ? { key, asc: !s.asc } : { key, asc: ascending[metric] })
  const ariaSort = (key: SortKey) => sort.key === key ? sort.asc ? 'ascending' : 'descending' : undefined
  const arrow = (key: SortKey) => sort.key === key ? sort.asc ? ' ↑' : ' ↓' : ''
  const head = (o: number) => {
    const d = new Date(now + o * 86400000)
    return <><b>{d.getMonth() + 1}/{d.getDate()}</b><small>{o === 0 ? t('今天', 'Today') : weekday.format(d)}</small></>
  }
  const unit = metric === 'temp' ? units.temperature : metric === 'wind' ? units.wind : metric === 'quality' ? t('评分', 'score') : units.snow
  const summaryName = metric === 'temp' ? t('均值', 'Mean') : metric === 'wind' ? t('最大', 'Max') : metric === 'quality' ? t('评分', 'Score') : t('合计', 'Total')
  const options = models.filter(m => m.id === model || !hidden.includes(m.id))

  return <section className="detail compare">
    <div className="compare-bar">
      <ResortSearch resorts={all} favorites={ids} placeholder={t('添加雪场到对比', 'Add a resort to compare')} onSelect={id => onAdd([id])} />
      {missing.length > 0 && rows.length < limit && <button onClick={() => onAdd(missing)}>{t(`加入我的雪场（${missing.length}）`, `Add my resorts (${missing.length})`)}</button>}
      <span className="muted">{rows.length}/{limit}</span>
    </div>
    <div className="controls compare-controls">
      <div className="mode-switch" role="group" aria-label={t('对比模式', 'Comparison mode')}>{(Object.keys(metrics) as Metric[]).map(m => <button key={m} aria-pressed={metric === m} onClick={() => setMetric(m)}>{metrics[m].name}</button>)}</div>
      <div className="mode-switch" role="group" aria-label={t('海拔', 'Elevation')}>{(Object.keys(bands) as Band[]).map(b => <button key={b} aria-pressed={band === b} onClick={() => setBand(b)}>{bands[b]}</button>)}</div>
      <div className="mode-switch" role="group" aria-label={t('时间窗口', 'Window')}>{(Object.keys(windows) as Window[]).map(w => <button key={w} aria-pressed={range === w} onClick={() => setRange(w)}>{windows[w][0]}</button>)}</div>
      <label>{t('模型', 'Model')} <select value={model} onChange={e => setModel(e.target.value)}>{[weighted, ...options].map(m => <option key={m.id} value={m.id}>{m.name}</option>)}</select></label>
    </div>
    <p className="compare-window">{metrics[metric].hint} {t('单位：', 'Unit: ')}{unit} · {bands[band]}{t('预报', ' forecast')}</p>
    {rows.length ? <div className="table-scroll" tabIndex={0} role="region" aria-label={t('雪场热力图，可横向滚动', 'Resort heatmap, scrolls horizontally')}>
      <table className="heatmap">
        <thead><tr>
          <th scope="col" className="heat-name">{t('雪场', 'Resort')}</th>
          <th scope="col" aria-sort={ariaSort('summary')} className="heat-summary"><button onClick={() => sortBy('summary')}>{summaryName}{arrow('summary')}</button></th>
          {offsets.map(o => <th scope="col" key={o} aria-sort={ariaSort(o)} className={o === 0 ? 'today' : o < 0 ? 'past' : undefined}><button onClick={() => sortBy(o)}>{head(o)}{arrow(o)}</button></th>)}
        </tr></thead>
        <tbody>{sorted.map(({ resort, point, error, loading, cells, summary }) => <tr key={resort.id}>
          <th scope="row" className="heat-name">
            <button className="heat-open" onClick={() => onOpen(resort.id)}>{resort.name}</button>
            <small>{point.kind === band ? '' : `${bands[band]}${t('无数据，用', ' n/a, using')} `}{elevationLabel(point, units)}</small>
            <button className="heat-remove" aria-label={`${t('移除', 'Remove')} ${resort.name}`} onClick={() => onRemove(resort.id)}>×</button>
          </th>
          {error ? <td colSpan={offsets.length + 1} className="error">{error}</td>
            : loading || !cells.length ? <td colSpan={offsets.length + 1} className="muted">{t('正在获取预报…', 'Loading forecast…')}</td>
            : <><td className="heat-summary">{summaryLabel(metric, summary, units)}</td>
              {cells.map((c, i) => <td key={offsets[i]} className={offsets[i] === 0 ? 'today' : undefined} style={paint(metric, c)} title={`${resort.name} · ${describe(metric, c, units)}`}>
                {label(metric, c, units)}
                {metric === 'powder' && c.grade && <i className="quality-strip" style={{ backgroundColor: gradeColors[c.grade] }} />}
              </td>)}</>}
        </tr>)}</tbody>
      </table>
    </div> : <p className="empty">{t('对比清单为空。用上方搜索添加雪场，或一键加入我的雪场。', 'The comparison list is empty. Add resorts with the search above, or add your resorts in one click.')}</p>}
    {(metric === 'quality' || metric === 'powder') && <p className="heat-legend">{gradeOrder.map(g => <span key={g}><i style={{ background: gradeColors[g] }} />{snowGrades[g].name}</span>)}</p>}
    {model === weighted.id && <p className="muted">{t('加权综合', 'Weighted blend')} = {weightLabel(weights)} · <a href="#settings">{t('修改权重', 'Edit weights')}</a></p>}
  </section>
}
