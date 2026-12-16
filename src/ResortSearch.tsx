import { t } from './i18n'
import { useId, useState, type KeyboardEvent } from 'react'
import { searchResorts, type Resort } from './catalog'
import { parseCoordinates } from './customLocations'

export function ResortSearch({ resorts, favorites, onSelect, onCustom, placeholder = t('搜索雪场或输入坐标', 'Search resorts or coordinates') }: { resorts: Resort[]; favorites: string[]; onSelect: (id: string) => void; onCustom?: (coordinates: string) => void; placeholder?: string }) {
  const [query, setQuery] = useState('')
  const [open, setOpen] = useState(false)
  const [active, setActive] = useState(0)
  const id = useId()
  const term = query.trim()
  const coordinates = onCustom && parseCoordinates(term) ? term : ''
  const suggestions = term && !coordinates ? searchResorts(term, resorts).slice(0, 8) : []
  const count = suggestions.length + (onCustom ? 1 : 0)
  const shown = open && Boolean(term || onCustom)
  const index = Math.min(active, count - 1)
  const choose = (i: number) => {
    if (i < suggestions.length) onSelect(suggestions[i].id)
    else onCustom?.(coordinates)
    setQuery('')
    setOpen(false)
    setActive(0)
  }
  const onKeyDown = (e: KeyboardEvent) => {
    if (e.nativeEvent.isComposing) return
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      setOpen(true)
      if (count) setActive((index + (e.key === 'ArrowDown' ? 1 : count - 1)) % count)
    } else if (e.key === 'Enter' && shown && count) {
      e.preventDefault()
      choose(index)
    } else if (e.key === 'Escape') {
      setOpen(false)
    }
  }
  const option = (i: number) => ({
    id: `${id}-${i}`, role: 'option', 'aria-selected': i === index,
    onMouseEnter: () => setActive(i), onClick: () => choose(i),
  })
  return <div className="search">
    <input role="combobox" aria-label={t('搜索雪场', 'Search resorts')} placeholder={placeholder} value={query} autoComplete="off"
      aria-expanded={shown} aria-controls={`${id}-list`} aria-autocomplete="list" aria-activedescendant={shown && count ? `${id}-${index}` : undefined}
      onChange={e => { setQuery(e.target.value); setOpen(true); setActive(0) }} onFocus={() => setOpen(true)} onClick={() => setOpen(true)} onBlur={() => setOpen(false)} onKeyDown={onKeyDown} />
    {shown && <ul id={`${id}-list`} role="listbox" aria-label={t('匹配的雪场', 'Matching resorts')} className="suggestions" onMouseDown={e => e.preventDefault()}>
      {suggestions.map((r, i) => <li key={r.id} {...option(i)}>
        <span><strong>{r.name}</strong><small>{r.region}</small></span>{favorites.includes(r.id) && <span className="saved" aria-label={t('已收藏', 'Favorite')}>★</span>}
      </li>)}
      {term && !coordinates && !suggestions.length && <li role="option" aria-disabled className="none">{t('没有匹配的雪场', 'No matching resorts')}</li>}
      {onCustom && <li {...option(suggestions.length)}><span><strong>{t('添加自定义坐标', 'Add a custom location')}</strong>{coordinates && <small>{coordinates}</small>}</span></li>}
    </ul>}
  </div>
}
