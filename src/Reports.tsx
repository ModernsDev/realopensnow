import { reports } from './reports/index'
import './reports.css'

export function Reports() {
  return <ul className="reports">{reports.map(({ slug, title, summary }) =>
    <li key={slug}>
      <time>{slug.slice(0, 10)}</time>
      <div>
        <h2><a href={`#reports/${slug}`}>{title}</a></h2>
        <p>{summary}</p>
      </div>
    </li>
  )}</ul>
}
