import { t } from './i18n'
import { Suspense, lazy, useEffect, useMemo, useRef, useState } from 'react'
import { defaultRange, defaultWeights, forecast, forecastExpired, resorts, snow, total, weighted, type ForecastPayload, type Mode } from './weather'
import { ForecastView, ModeSwitch, SnowTotals } from './Forecast'
import { Observations } from './ResortObservations'
import { observationStations, useObservations } from './observations'
import { Comparison, type Band } from './Comparison'
import { compareLimit, readCompare, saveCompare } from './compareList'
import { elevationLabel, queryBlockReason } from './catalog'
import { ResortSearch } from './ResortSearch'
import { readFavorites, saveFavorites } from './favorites'
import { customResort, readCustomLocations, saveCustomLocations, validLocation, type CustomLocation } from './customLocations'
import { accountsEnabled, loadAccount, saveUserData, signIn, signOut, type Account, type UserData } from './account'
import { CustomLocationForm } from './CustomLocationForm'
import { Settings } from './Settings'
import { elevation, metric, readUnits, saveUnits, validUnits, type Units } from './units'
import { defaultChartLayers, readChartLayers, saveChartLayers, validChartLayers, type ChartLayers } from './chartLayers'
import { confirmForecastRange, pendingForecastRange, readForecastRange, saveForecastRange, validForecastRange, type ForecastRange } from './forecastRange'
import { readHidden, readWeights, saveSettings, validHidden, validWeights } from './weights'
import { Reports } from './Reports'
import { reports } from './reports/index'
import { Regions } from './Regions'
import './App.css'

const SnowMountain = lazy(() => import('./SnowMountain'))

type ForecastResult = { request: { key: string } } & ({ data: ForecastPayload; error?: never } | { error: string; data?: never })

const views = { resorts: t('我的雪场', 'My resorts'), compare: t('雪场对比', 'Compare'), reports: t('专题报告', 'Reports'), regions: t('北美区域雪势', 'Regions'), settings: t('设置', 'Settings') }
type View = keyof typeof views
const currentView = (hash: string): View => {
  const view = hash.startsWith('#reports/') ? 'reports' : hash.slice(1)
  return Object.hasOwn(views, view) ? view as View : 'resorts'
}

const linkedResort = () => {
  const id = window.location.hash.match(/^#resorts\/(.+)$/)?.[1]
  return id && resorts.some(r => r.id === id) ? id : undefined
}

const storage = () => localStorage
const elevationRange = (r: typeof resorts[number], units: Units) => {
  const values = r.points.filter(p => p.kind !== 'reference' && p.elevation.value !== null).map(p => p.elevation.value!)
  const [low, high] = [Math.min(...values), Math.max(...values)]
  return low === high ? `${elevation(low, units)} ${units.elevation}` : `${elevation(low, units)}–${elevation(high, units)} ${units.elevation}`
}
const idsOf = (locations: CustomLocation[]) => new Set([...resorts, ...locations].map(r => r.id))

function App() {
  const [customState, setCustomState] = useState(() => readCustomLocations(storage))
  const custom = customState.locations
  const customResorts = useMemo(() => custom.map(customResort), [custom])
  const allResorts = useMemo(() => [...customResorts, ...resorts], [customResorts])
  const byId = useMemo(() => new Map(allResorts.map(r => [r.id, r])), [allResorts])
  const [initialCoordinates, setInitialCoordinates] = useState<string | null>(null)
  const [favoriteState, setFavoriteState] = useState(() => readFavorites(document, storage, idsOf(custom)))
  const favorites = favoriteState.ids
  const [selected, setSelected] = useState(() => linkedResort() ?? favoriteState.ids[0] ?? '')
  const [pointIds, setPointIds] = useState<Record<string, string>>({})
  const pointFor = (r: typeof resorts[number]) => r.points.find(p => p.id === pointIds[r.id]) ?? r.points.find(p => !queryBlockReason(r, p)) ?? r.points[0]
  const [compareState, setCompareState] = useState(() => ({ ids: readCompare(storage, idsOf(custom), favoriteState.ids), error: null as string | null }))
  const compareIds = compareState.ids
  const setCompare = (ids: string[]) => setCompareState({ ids, error: saveCompare(ids, storage) })
  const [band, setBand] = useState<Band>('base')
  const comparePoint = (r: typeof resorts[number]) => r.points.find(p => p.kind === band && !queryBlockReason(r, p)) ?? r.points.find(p => p.kind !== 'reference' && !queryBlockReason(r, p)) ?? r.points[0]
  const [comparisonModel, setComparisonModel] = useState(weighted.id)
  const [mode, setMode] = useState<Mode>('simple')
  const [weightState, setWeightState] = useState(() => {
    const { weights, error } = readWeights(document, storage)
    const hidden = readHidden(document, storage)
    return { weights, hidden: hidden.hidden, error: error ?? hidden.error }
  })
  const [units, setUnitsState] = useState(() => readUnits(storage))
  const setUnits = (next: Units) => { saveUnits(next, storage); setUnitsState(next) }
  const [chartLayers, setChartLayersState] = useState(() => readChartLayers(storage))
  const setChartLayers = (next: ChartLayers) => { saveChartLayers(next, storage); setChartLayersState(next) }
  const [range, setRangeState] = useState(() => readForecastRange(storage))
  const rangeWhileLoading = useRef<ForecastRange | null>(null)
  const [hash, setHash] = useState(window.location.hash)
  const view = currentView(hash)
  const report = reports.find(r => hash === `#reports/${r.slug}`)
  const title = report?.title ?? views[view]
  useEffect(() => { document.title = `RealOpenSnow · ${title}` }, [title])
  const [account, setAccount] = useState<Account | null | undefined>(accountsEnabled ? undefined : null)
  const [accountError, setAccountError] = useState<string | null>(null)
  const saving = useRef(Promise.resolve())
  const setRange = (next: ForecastRange) => {
    if (account === undefined) rangeWhileLoading.current = next
    saveForecastRange(next, storage, account?.id)
    setRangeState(next)
  }
  const applyUserData = (data: UserData) => {
    const locations = data.customLocations.filter(validLocation)
    const ids = idsOf(locations)
    const next = data.favorites.filter(id => ids.has(id))
    const merged = { ...defaultWeights, ...data.weights }
    const weights = validWeights(merged) ? merged : defaultWeights
    const hidden = validHidden(data.hidden) ? data.hidden : []
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    setFavoriteState({ ids: next, error: saveFavorites(next, storage, ids) })
    setWeightState({ weights, hidden, error: saveSettings(weights, hidden, storage) })
    setUnits(validUnits(data.units) ? data.units : metric)
    setChartLayers(validChartLayers(data.chartLayers) ? data.chartLayers : defaultChartLayers)
    setCompare(data.compare.filter(id => ids.has(id)).slice(0, compareLimit))
    setSelected(prev => ids.has(prev) ? prev : next[0] ?? '')
  }
  useEffect(() => {
    if (!accountsEnabled) return
    loadAccount().then(result => {
      if (result) {
        const { user, data } = result
        if (data) applyUserData(data)
        const pending = rangeWhileLoading.current ?? pendingForecastRange(user.id, storage)
        if (pending || data) {
          const next = pending ?? (validForecastRange(data?.forecastRange) ? data.forecastRange : defaultRange)
          saveForecastRange(next, storage, rangeWhileLoading.current ? user.id : undefined)
          setRangeState(next)
        }
      }
      setAccount(result?.user ?? null)
    }).catch(e => { setAccount(null); setAccountError(e.message) })
  }, [])
  useEffect(() => {
    if (!account) return
    const data = { favorites, compare: compareIds, customLocations: custom, weights: weightState.weights, hidden: weightState.hidden, units, chartLayers, forecastRange: range }
    const timer = setTimeout(() => {
      saving.current = saving.current.then(async () => {
        const error = await saveUserData(data)
        if (!error) confirmForecastRange(account.id, range, storage)
        setAccountError(error)
      }).catch(e => setAccountError(e.message))
    }, 600)
    return () => clearTimeout(timer)
  }, [account, favorites, compareIds, custom, weightState.weights, weightState.hidden, units, chartLayers, range])
  const navigate = (next: View) => {
    window.location.hash = next
    setHash(window.location.hash)
  }
  useEffect(() => {
    const onHashChange = () => {
      setHash(window.location.hash)
      const id = linkedResort()
      if (id || currentView(window.location.hash) === 'reports') window.scrollTo(0, 0)
      if (id) { setSelected(id); setInitialCoordinates(null) }
    }
    window.addEventListener('hashchange', onHashChange)
    return () => window.removeEventListener('hashchange', onHashChange)
  }, [])
  const [now, setClock] = useState(Date.now)
  useEffect(() => {
    const update = () => setClock(Date.now())
    const timer = window.setInterval(update, 1000)
    document.addEventListener('visibilitychange', update)
    return () => {
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', update)
    }
  }, [])
  const [revision, setRevision] = useState(0)
  const [results, setResults] = useState<Record<string, ForecastResult>>({})
  const resort = byId.get(selected) ?? resorts[0]
  const observed = useObservations(resort.id)
  const observedDaily = observed && 'readings' in observed ? observed.readings.daily : {}
  const observedTemps = observed && 'readings' in observed ? observed.readings.temps : {}
  const observedWinds = observed && 'readings' in observed ? observed.readings.winds : {}
  const point = pointFor(resort)
  const key = `${resort.id}-${point.id}`
  const blocked = queryBlockReason(resort, point)
  const queryKeys = [...new Set([...[resort.id, ...favorites].map(id => { const r = byId.get(id)!; return `${id}:${pointFor(r).id}` }), ...(view === 'compare' ? compareIds.map(id => { const r = byId.get(id)!; return `${id}:${comparePoint(r).id}` }) : [])])].sort().join('|')
  const requestKey = `${revision}`
  const [request, setRequest] = useState({ key: requestKey })
  if (request.key !== requestKey) setRequest({ key: requestKey })
  const pending = (k: string) => results[k]?.request !== request
  const active = (k: string) => {
    const { data, error } = results[k] ?? {}
    if (pending(k) || !data || forecastExpired(data, now)) return { error }
    const prefs = { weights: weightState.weights, hidden: weightState.hidden }
    const view = { ...data, ...prefs, past: { ...data.past, ...prefs }, extended: { ...data.extended, ...prefs }, periods: { ...data.periods, ...prefs } }
    return { data: view, error }
  }
  const { data, error } = active(key)
  const expired = queryKeys.split('|').some(entry => { const data = results[entry.replace(':', '-')]?.data; return !!data && forecastExpired(data, now) })
  const [wasExpired, setWasExpired] = useState(expired)
  if (expired !== wasExpired) { setWasExpired(expired); if (expired) setRevision(r => r + 1) }
  const resultsRef = useRef(results)
  useEffect(() => { resultsRef.current = results })
  useEffect(() => {
    const controller = new AbortController()
    const queries = queryKeys.split('|').filter(entry => resultsRef.current[entry.replace(':', '-')]?.request !== request).map(entry => {
      const [id, pointId] = entry.split(':')
      const r = byId.get(id)!
      const p = r.points.find(p => p.id === pointId)!
      return { r, p, k: `${id}-${pointId}` }
    }).filter(({ r, p }) => !queryBlockReason(r, p))
    for (const { r, p, k } of queries) {
      const load = (attempt: number): Promise<ForecastPayload> => forecast(r, p, controller.signal).catch(e => attempt < 3 && !controller.signal.aborted
        ? new Promise(resolve => setTimeout(resolve, 5000 * (attempt + 1))).then(() => load(attempt + 1)) : Promise.reject(e))
      load(0).then(data => {
        if (!controller.signal.aborted) setResults(prev => ({ ...prev, [k]: { request, data } }))
      }).catch(e => {
        if (!controller.signal.aborted) setResults(prev => ({ ...prev, [k]: { request, error: e.message } }))
      })
    }
    return () => controller.abort()
  }, [queryKeys, request, byId])
  const toggle = (id: string) => {
    const next = favorites.includes(id) ? favorites.filter(x => x !== id) : [...favorites, id]
    setFavoriteState({ ids: next, error: saveFavorites(next, storage, idsOf(custom)) })
  }
  const addLocation = (location: CustomLocation) => {
    const locations = [...custom, location]
    const next = [...favorites, location.id]
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    setFavoriteState({ ids: next, error: saveFavorites(next, storage, idsOf(locations)) })
    setSelected(location.id)
    setInitialCoordinates(null)
  }
  const removeLocation = (id: string) => {
    const locations = custom.filter(l => l.id !== id)
    const next = favorites.filter(x => x !== id)
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    setFavoriteState({ ids: next, error: saveFavorites(next, storage, idsOf(locations)) })
    setCompare(compareIds.filter(value => value !== id))
    setSelected(next[0] ?? '')
  }
  const tracked = favorites.map(id => byId.get(id)!)
  return <><header className="topbar"><div className="topbar-inner"><a className="brand" href="/"><img src="/favicon.svg" alt="" />RealOpenSnow</a><nav aria-label={t('主导航', 'Main navigation')}>{(Object.keys(views) as View[]).map(name => <button aria-current={view === name ? 'page' : undefined} className={view === name ? 'active' : ''} onClick={() => navigate(name)} key={name}>{views[name]}</button>)}</nav><div className="actions"><ResortSearch resorts={allResorts} favorites={favorites} onSelect={id => { setSelected(id); setInitialCoordinates(null); navigate('resorts') }} onCustom={coordinates => { setInitialCoordinates(coordinates); navigate('resorts') }} />{accountsEnabled && account !== undefined && (account ? <button className="account" title={account.email} onClick={() => signOut().then(() => setAccount(null), e => setAccountError(e.message))}>{account.name} · {t('退出', 'Sign out')}</button> : <button className="account" onClick={() => signIn().catch(e => setAccountError(e.message))}>{t('Google 登录', 'Sign in with Google')}</button>)}</div></div></header><div className={view === 'reports' ? 'page-head report-head' : 'page-head'}><Suspense><SnowMountain /></Suspense><div className="page-head-inner"><h1>{title}</h1>{report && <strong>{report.dates}</strong>}</div></div><main>
    {accountError && <div role="alert" className="empty error">{accountError}<button onClick={() => setAccountError(null)}>{t('关闭', 'Dismiss')}</button></div>}
    {favoriteState.error && <div role="alert" className="empty error">{favoriteState.error}<button onClick={() => setFavoriteState({ ids: favorites, error: saveFavorites(favorites, storage, idsOf(custom)) })}>{t('重试保存收藏', 'Retry saving favorites')}</button></div>}
    {compareState.error && <div role="alert" className="empty error">{compareState.error}<button onClick={() => setCompare(compareIds)}>{t('重试保存', 'Retry saving')}</button></div>}
    {customState.error && <div role="alert" className="empty error">{customState.error}<button onClick={() => setCustomState({ locations: custom, error: saveCustomLocations(custom, storage) })}>{t('保存当前地点列表', 'Save location list')}</button></div>}
    {weightState.error && view !== 'settings' && <div role="alert" className="empty error">{weightState.error}<button onClick={() => navigate('settings')}>{t('打开设置', 'Open settings')}</button></div>}
    {report ? <report.Article unit={units.snow} /> : view === 'reports' ? <Reports /> : view === 'settings' ? <Settings units={units} onUnits={setUnits} weights={weightState.weights} hidden={weightState.hidden} error={weightState.error} onSave={(weights, hidden) => setWeightState({ weights, hidden, error: saveSettings(weights, hidden, storage) })} /> : view === 'regions' ? <Regions units={units} /> : view === 'resorts' ? <div className="workspace"><section className="resort-list" aria-label={t('雪场列表', 'Resort list')}>{tracked.length ? tracked.map(r => { const f = active(`${r.id}-${pointFor(r).id}`).data; return <div key={r.id} className={`resort ${resort.id === r.id ? 'selected' : ''}`}><button className="resort-select" aria-pressed={resort.id === r.id} onClick={() => { setSelected(r.id); setInitialCoordinates(null) }}><strong>{r.name}</strong><span>{r.region}</span><span>{elevationRange(r, units)}</span>{f && <span className="resort-snow">{t('过去 7 天', 'Past 7d')} <b>{snow(total(f.past, weighted.id), units.snow)}</b> · {t('未来 7 天', 'Next 7d')} <b>{snow(total(f, weighted.id), units.snow)}</b> {units.snow}</span>}</button><button className={`star ${favorites.includes(r.id) ? 'saved' : ''}`} aria-label={`${favorites.includes(r.id) ? t('取消收藏', 'Unfavorite') : t('收藏', 'Favorite')} ${r.name}`} onClick={() => toggle(r.id)}>{favorites.includes(r.id) ? '★' : '☆'}</button></div> }) : <p className="empty">{t('还没有收藏雪场。用右上角搜索打开雪场，再点标题旁的“添加”。', 'No favorite resorts yet. Search for a resort at the top right, then click “Add” next to its name.')}</p>}</section>{initialCoordinates !== null ? <CustomLocationForm key={initialCoordinates} initialCoordinates={initialCoordinates} onAdd={addLocation} onCancel={() => setInitialCoordinates(null)} /> : !byId.has(selected) ? <section className="detail"><p role="status" className="empty">{t('收藏后可在这里查看雪场详情。', 'Favorite a resort to see its details here.')}</p></section> : <section className="detail"><div className="detail-header"><div className="detail-title"><h2>{resort.name}</h2><button className={`title-star ${favorites.includes(resort.id) ? 'saved' : ''}`} aria-pressed={favorites.includes(resort.id)} aria-label={`${favorites.includes(resort.id) ? t('取消收藏', 'Unfavorite') : t('收藏', 'Favorite')} ${resort.name}`} title={favorites.includes(resort.id) ? t('从我的雪场移除', 'Remove from my resorts') : t('添加到我的雪场', 'Add to my resorts')} onClick={() => toggle(resort.id)}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2.6l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.5l-5.9 3.1 1.2-6.5-4.8-4.6 6.6-.9z" /></svg><span>{favorites.includes(resort.id) ? t('已添加', 'Added') : t('添加', 'Add')}</span></button></div><div className="controls"><ModeSwitch mode={mode} setMode={setMode} /><label>{t('海拔', 'Elevation')} <select aria-label={t('海拔', 'Elevation')} value={point.id} onChange={e => setPointIds(prev => ({ ...prev, [resort.id]: e.target.value }))}>{resort.points.map(p => <option key={p.id} value={p.id}>{p.name} · {elevationLabel(p, units)}</option>)}</select></label>{resort.custom && <button onClick={() => { if (window.confirm(t(`删除自定义地点“${resort.name}”？`, `Delete custom location “${resort.name}”?`))) removeLocation(resort.id) }}>{t('删除地点', 'Delete location')}</button>}</div></div>{(!resort.custom || (data && mode === 'simple')) && <Observations resort={resort} result={observed} units={units} now={now}>{data && mode === 'simple' && <SnowTotals data={data} days={range} units={units} />}</Observations>}{blocked ? <p role="status" className="empty">{blocked}</p> : error ? <div role="alert" className="empty error">{error}</div> : data ? <ForecastView data={data} observed={observationStations[resort.id] ? observedDaily : undefined} observedTemps={observedTemps} observedWinds={observedWinds} days={range} onDays={setRange} units={units} mode={mode} layers={chartLayers} onLayers={setChartLayers} id={`forecast-${resort.id}-${point.id}`} /> : <p role="status" className="empty">{t('正在获取预报…', 'Loading forecast…')}</p>}</section>}</div> : <Comparison
      rows={compareIds.map(id => {
        const r = byId.get(id)!
        const point = comparePoint(r)
        const k = `${r.id}-${point.id}`
        const blocked = queryBlockReason(r, point)
        const result = active(k)
        return { resort: r, point, data: result.data, error: blocked || result.error, loading: !blocked && pending(k) }
      })}
      all={allResorts}
      favorites={favorites}
      limit={compareLimit}
      band={band}
      setBand={setBand}
      onAdd={ids => setCompare([...compareIds, ...ids.filter(id => !compareIds.includes(id))].slice(0, compareLimit))}
      onRemove={id => setCompare(compareIds.filter(value => value !== id))}
      onOpen={id => { setSelected(id); setInitialCoordinates(null); navigate('resorts') }}
      weights={weightState.weights}
      hidden={weightState.hidden}
      model={comparisonModel}
      setModel={setComparisonModel}
      units={units}
      now={now}
    />}</main></>
}
export default App
