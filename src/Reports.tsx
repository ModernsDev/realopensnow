import { t } from './i18n'
import './reports.css'

const reports = [
  {
    file: '2026-12-15-ikon-full.html',
    title: t('Ikon Full 跨年滑雪报告', 'Ikon Full holiday snow report'),
    summary: t('2026/12/23 至 2027/1/4，比较美西与加西 12 座雪场的积雪、降雪预报和三条转场路线。', 'Snow depth, snowfall forecasts and three routes across 12 resorts in the western US and Canada, Dec 23, 2026 to Jan 4, 2027.'),
  },
]

export function Reports() {
  return <ul className="reports">{reports.map(({ file, title, summary }) => {
    const url = '/reports/' + file
    return <li key={file}>
      <time>{file.slice(0, 10)}</time>
      <div>
        <h2><a href={url}>{title}</a></h2>
        <p>{summary}</p>
      </div>
      <a href={url} download={file} aria-label={t('下载 ', 'Download ') + title}>{t('下载 HTML', 'Download HTML')} ↓</a>
    </li>
  })}</ul>
}
