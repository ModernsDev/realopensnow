import { t } from './i18n'
import { Suspense, lazy, useEffect, useMemo, useRef, useState } from 'react'
import { defaultRange, defaultWeights, forecast, forecastExpired, resorts, weighted, type ForecastPayload, type Mode } from './weather'
import { ForecastView, ModeSwitch, SnowTotals } from './Forecast'
import { Observations } from './ResortObservations'
import { observationStations, useObservations } from './observations'
import { Comparison, type Band } from './Comparison'
import { compareLimit, readCompare, saveCompare } from './compareList'
import { elevationLabel, queryBlockReason } from './catalog'
import { ResortSearch } from './ResortSearch'
import { defaultFavorites } from './favorites'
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

type ForecastResult = { request: number } & ({ data: ForecastPayload; error?: never } | { error: string; data?: never })

const views = { compare: t('雪场对比', 'Compare'), reports: t('专题报告', 'Reports'), regions: t('北美区域雪势', 'Regions'), settings: t('设置', 'Settings') }
type View = keyof typeof views
const currentView = (hash: string): View => {
  const view = hash.startsWith('#reports/') ? 'reports' : hash.slice(1)
  return Object.hasOwn(views, view) ? view as View : 'compare'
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
  const [pointIds, setPointIds] = useState<Record<string, string>>({})
  const [compareState, setCompareState] = useState(() => readCompare(storage, idsOf(custom), defaultFavorites))
  const compareIds = compareState.ids
  const setCompare = (ids: string[]) => setCompareState({ ids, error: saveCompare(ids, storage) })
  const [band, setBand] = useState<Band>('base')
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
  const resort = initialCoordinates === null && hash.startsWith('#resorts/') ? byId.get(hash.slice('#resorts/'.length)) : undefined
  const view = initialCoordinates !== null ? 'location' : resort ? 'resort' : currentView(hash)
  const report = view === 'reports' && reports.find(r => hash === `#reports/${r.slug}`)
  const title = view === 'location' ? t('自定义地点', 'Custom location') : view === 'resort' ? resort!.name
    : view === 'compare' ? t('雪场对比', 'Compare resorts') : report ? report.title : views[view]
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
    const merged = { ...defaultWeights, ...data.weights }
    const weights = validWeights(merged) ? merged : defaultWeights
    const hidden = validHidden(data.hidden) ? data.hidden : []
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    setWeightState({ weights, hidden, error: saveSettings(weights, hidden, storage) })
    setUnits(validUnits(data.units) ? data.units : metric)
    setChartLayers(validChartLayers(data.chartLayers) ? data.chartLayers : defaultChartLayers)
    setCompare(data.compare.filter(id => ids.has(id)).slice(0, compareLimit))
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
    const data = { compare: compareIds, customLocations: custom, weights: weightState.weights, hidden: weightState.hidden, units, chartLayers, forecastRange: range }
    const timer = setTimeout(() => {
      saving.current = saving.current.then(async () => {
        const error = await saveUserData(data)
        if (!error) confirmForecastRange(account.id, range, storage)
        setAccountError(error)
      }).catch(e => setAccountError(e.message))
    }, 600)
    return () => clearTimeout(timer)
  }, [account, compareIds, custom, weightState.weights, weightState.hidden, units, chartLayers, range])
  const navigate = (next: string) => {
    setInitialCoordinates(null)
    window.location.hash = next
  }
  useEffect(() => {
    const onHashChange = () => {
      setHash(window.location.hash)
      setInitialCoordinates(null)
      window.scrollTo(0, 0)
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
  const observed = useObservations(resort?.id ?? '')
  const readings = observed && 'readings' in observed ? observed.readings : undefined
  const showComparison = view === 'compare' && account !== undefined
  const queries = useMemo(() => {
    const visible = resort ? [resort] : showComparison ? compareIds.map(id => byId.get(id)!) : []
    return visible.map(r => {
      const point = resort
        ? r.points.find(p => p.id === pointIds[r.id]) ?? r.points.find(p => !queryBlockReason(r, p)) ?? r.points[0]
        : r.points.find(p => p.kind === band && !queryBlockReason(r, p)) ?? r.points.find(p => p.kind !== 'reference' && !queryBlockReason(r, p)) ?? r.points[0]
      return { resort: r, point, key: `${r.id}-${point.id}`, blocked: queryBlockReason(r, point) }
    })
  }, [resort, showComparison, compareIds, byId, pointIds, band])
  const [request, setRequest] = useState(0)
  const [results, setResults] = useState<Record<string, ForecastResult>>({})
  const expired = queries.some(({ key }) => {
    const data = results[key]?.data
    return !!data && forecastExpired(data, now)
  })
  const [wasExpired, setWasExpired] = useState(expired)
  if (expired !== wasExpired) { setWasExpired(expired); if (expired) setRequest(n => n + 1) }
  const resultsRef = useRef(results)
  useEffect(() => { resultsRef.current = results })
  useEffect(() => {
    const controller = new AbortController()
    for (const { resort, point, key, blocked } of queries) {
      if (blocked || resultsRef.current[key]?.request === request) continue
      const load = (attempt: number): Promise<ForecastPayload> => forecast(resort, point, controller.signal).catch(e => attempt < 3 && !controller.signal.aborted
        ? new Promise(resolve => setTimeout(resolve, 5000 * (attempt + 1))).then(() => load(attempt + 1)) : Promise.reject(e))
      load(0).then(data => {
        if (!controller.signal.aborted) setResults(prev => ({ ...prev, [key]: { request, data } }))
      }).catch(e => {
        if (!controller.signal.aborted) setResults(prev => ({ ...prev, [key]: { request, error: e.message } }))
      })
    }
    return () => controller.abort()
  }, [queries, request])
  const rows = queries.map(({ resort, point, key, blocked }) => {
    const result = results[key]
    const loading = !blocked && result?.request !== request
    const data = result?.data
    const prefs = { weights: weightState.weights, hidden: weightState.hidden }
    return {
      resort, point, loading, error: blocked || result?.error,
      data: !loading && data && !forecastExpired(data, now)
        ? { ...data, ...prefs, past: { ...data.past, ...prefs }, extended: { ...data.extended, ...prefs }, periods: { ...data.periods, ...prefs } }
        : undefined,
    }
  })
  const [detail] = rows
  const addToCompare = (id: string) => setCompare([...compareIds, id])
  const addLocation = (location: CustomLocation) => {
    const locations = [...custom, location]
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    navigate(`resorts/${location.id}`)
  }
  const removeLocation = (id: string) => {
    const locations = custom.filter(l => l.id !== id)
    setCustomState({ locations, error: saveCustomLocations(locations, storage) })
    setCompare(compareIds.filter(value => value !== id))
    navigate('compare')
  }
  return <>
    <header className="topbar"><div className="topbar-inner">
      <a className="brand" href="/"><img src="/favicon.svg" alt="" />RealOpenSnow</a>
      <nav aria-label={t('主导航', 'Main navigation')}>{(Object.keys(views) as View[]).map(name =>
        <button aria-current={view === name ? 'page' : undefined} className={view === name ? 'active' : ''} onClick={() => navigate(name)} key={name}>{views[name]}</button>
      )}</nav>
      <div className="actions">
        <ResortSearch resorts={allResorts} onSelect={id => navigate(`resorts/${id}`)} onCustom={setInitialCoordinates} />
        {accountsEnabled && account !== undefined && (account
          ? <button className="account" title={account.email} onClick={() => signOut().then(() => setAccount(null), e => setAccountError(e.message))}>{account.name} · {t('退出', 'Sign out')}</button>
          : <button className="account" onClick={() => signIn().catch(e => setAccountError(e.message))}>{t('Google 登录', 'Sign in with Google')}</button>)}
      </div>
    </div></header>
    <div className={view === 'reports' ? 'page-head report-head' : view === 'compare' ? 'page-head compare-head' : 'page-head'}>
      <Suspense><SnowMountain /></Suspense>
      <div className="page-head-inner">
        <h1>{title}</h1>
        {report && <strong>{report.dates}</strong>}
        {view === 'compare' && <a className="ios-banner" href="mailto:hello@moderns.dev">
          <svg viewBox="0 0 24 24" aria-hidden="true"><rect x="5" y="1.5" width="14" height="21" rx="3" /><path d="M10 4h4M11 19.5h2M5 15l5-6 4 5 2-2 3 3" /></svg>
          <span><strong>{t('降雪追踪已移至 iOS App', 'Snowfall tracking has moved to our iOS app')}</strong>{t('如有需要，请联系', 'For access, email')} <u>hello@moderns.dev</u></span>
        </a>}
      </div>
    </div>
    <main>
      {accountError && <div role="alert" className="empty error">{accountError}<button onClick={() => setAccountError(null)}>{t('关闭', 'Dismiss')}</button></div>}
      {compareState.error && <div role="alert" className="empty error">{compareState.error}<button onClick={() => setCompare(compareIds)}>{t('保存当前对比清单', 'Save current comparison')}</button></div>}
      {customState.error && <div role="alert" className="empty error">{customState.error}<button onClick={() => setCustomState({ locations: custom, error: saveCustomLocations(custom, storage) })}>{t('保存当前地点列表', 'Save location list')}</button></div>}
      {weightState.error && view !== 'settings' && <div role="alert" className="empty error">{weightState.error}<button onClick={() => navigate('settings')}>{t('打开设置', 'Open settings')}</button></div>}
      {report ? <report.Article unit={units.snow} />
        : view === 'reports' ? <Reports />
        : view === 'settings' ? <Settings units={units} onUnits={setUnits} weights={weightState.weights} hidden={weightState.hidden} error={weightState.error} onSave={(weights, hidden) => setWeightState({ weights, hidden, error: saveSettings(weights, hidden, storage) })} />
        : view === 'regions' ? <Regions units={units} />
        : initialCoordinates !== null ? <CustomLocationForm key={initialCoordinates} initialCoordinates={initialCoordinates} onAdd={addLocation} onCancel={() => setInitialCoordinates(null)} />
        : resort ? <section className="detail">
          <div className="detail-header">
            <div className="detail-title">
              <strong>{resort.region} · {elevationRange(resort, units)}</strong>
              {account === undefined || compareIds.includes(resort.id) || compareIds.length >= compareLimit
                ? <a href="#compare">{t('查看对比', 'View comparison')}</a>
                : <button onClick={() => { addToCompare(resort.id); navigate('compare') }}>{t('加入对比', 'Add to comparison')}</button>}
            </div>
            <div className="controls">
              <ModeSwitch mode={mode} setMode={setMode} />
              <label>{t('海拔', 'Elevation')} <select aria-label={t('海拔', 'Elevation')} value={detail.point.id} onChange={e => setPointIds(prev => ({ ...prev, [resort.id]: e.target.value }))}>{resort.points.map(p => <option key={p.id} value={p.id}>{p.name} · {elevationLabel(p, units)}</option>)}</select></label>
              {resort.custom && <button onClick={() => { if (window.confirm(t(`删除自定义地点“${resort.name}”？`, `Delete custom location “${resort.name}”?`))) removeLocation(resort.id) }}>{t('删除地点', 'Delete location')}</button>}
            </div>
          </div>
          {(!resort.custom || (detail.data && mode === 'simple')) && <Observations resort={resort} result={observed} units={units} now={now}>
            {detail.data && mode === 'simple' && <SnowTotals data={detail.data} days={range} units={units} />}
          </Observations>}
          {detail.error ? <div role="alert" className="empty error">{detail.error}</div>
            : detail.data ? <ForecastView data={detail.data} observed={observationStations[resort.id] ? readings?.daily ?? {} : undefined} observedTemps={readings?.temps ?? {}} observedWinds={readings?.winds ?? {}} days={range} onDays={setRange} units={units} mode={mode} layers={chartLayers} onLayers={setChartLayers} id={`forecast-${resort.id}-${detail.point.id}`} />
            : <p role="status" className="empty">{t('正在获取预报…', 'Loading forecast…')}</p>}
        </section>
        : !showComparison ? <p className="empty" role="status">{t('正在读取对比清单…', 'Loading comparison list…')}</p>
        : <Comparison
          rows={rows}
          all={allResorts}
          band={band}
          setBand={setBand}
          onAdd={addToCompare}
          onRemove={id => setCompare(compareIds.filter(value => value !== id))}
          weights={weightState.weights}
          hidden={weightState.hidden}
          model={comparisonModel}
          setModel={setComparisonModel}
          units={units}
          now={now}
        />}
    </main>
  </>
}
export default App
