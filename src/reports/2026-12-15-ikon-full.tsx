import { t } from '../i18n'
import type { Units } from '../units'
import { snow } from '../weather'
import './holiday.css'

type Amount = number | [number, number]
type Row = [id: string, name: string, region: string, depth: Amount, snowfall: Amount, open: number | null, access: string, forecast: string, source: string]

const utah = 'https://www.skiutah.com/snowreport/print'
const canada = 'https://www.snowseekers.ca/conditions'
const seven = t('7 天', '7 days')
const shared = t('共享 7 天', '7 shared')
const unlimited = t('不限', 'Unlimited')
const rows: Row[] = [
  ['alta', 'Alta', 'UT', 142, 3, 93, shared, 'alta', utah],
  ['snowbird', 'Snowbird', 'UT', 140, 3, 78, shared, 'snowbird', utah],
  ['us-ut-brighton-resort', 'Brighton', 'UT', 124, 8, 95, seven, 'brighton', utah],
  ['ca-bc-revelstoke-mountain-resort', 'Revelstoke', 'BC', 116, 13, null, seven, 'revelstoke', 'https://www.revelstokemountainresort.com/internal/printable-avalanche-report/'],
  ['us-wy-jackson-hole-mountain-resort', 'Jackson Hole', 'WY', [89, 127], 12, 50, seven, 'jackson-hole', 'https://www.onthesnow.com/wyoming/jackson-hole/skireport'],
  ['ca-ab-banff-sunshine-village', 'Banff Sunshine', 'AB', 100, 1, 51, shared, 'banff_sunshine', canada],
  ['us-ut-solitude-mountain-resort', 'Solitude', 'UT', 94, 3, 65, unlimited, 'solitude', utah],
  ['us-ut-snowbasin-resort', 'Snowbasin', 'UT', 91, 2, 77, seven, 'snowbasin', utah],
  ['us-mt-big-sky-resort', 'Big Sky', 'MT', 84, 1, 70, seven, 'big-sky', 'https://www.onthesnow.com/montana/big-sky-resort/skireport'],
  ['ca-bc-sun-peaks-resort', 'Sun Peaks', 'BC', 83, 6, 42, seven, 'sun_peaks', canada],
  ['ca-ab-lake-louise-ski-area', 'Lake Louise', 'AB', 62, [1, 2], 24, shared, 'lake_louise', canada],
  ['us-co-steamboat-ski-resort', 'Steamboat', 'CO', [53, 91], 6, 15, unlimited, 'steamboat', 'https://www.onthesnow.com/colorado/steamboat/skireport'],
]

export function HolidayReport({ unit }: { unit: Units['snow'] }) {
  const amount = (value: Amount) => (Array.isArray(value) ? value : [value]).map(n => Number(snow(n, unit))).join('–')
  return <article className="holiday">
    <header>
      <div className="holiday-meta"><a href="#reports">← {t('专题报告', 'Reports')}</a>　/　{t('2026 年 12 月 18 日快照', 'Snapshot · Dec 18, 2026')}</div>
      <h2>{t('先滑犹他，跨年去 Jackson Hole', 'Start in Utah, then head to Jackson Hole for New Year’s')}</h2>
      <p>{t('Alta 和 Snowbird 雪底最厚，Alta、Brighton 已开放九成以上雪道，适合先滑。Jackson Hole 仍只开一半，但圣诞周新雪预报在美国几场中最多，留到后半程。如果开放范围没有扩大，就留在犹他。', 'Alta and Snowbird have the deepest snow, and Alta and Brighton have more than 90% of runs open, so start there. Jackson Hole is still half open but has the most forecast snow of the US resorts over Christmas, so save it for the second half. Stay in Utah if terrain stays limited.')}</p>
      <div className="holiday-scope">
        <strong>{t('选场前提', 'Scope and assumptions')}</strong>
        <p>{t('12/23 至 1/4 共 13 天，含往返。只选美西与加西的 Ikon Full 雪场，排除加州、华盛顿州、俄勒冈州和 BC 沿海。可换住宿，两条主要路线各留一天自驾转场，可从不同机场进出。', 'The 13 days from Dec 23 to Jan 4 include travel. Only Ikon Full resorts in the western US and Canada are considered, excluding California, Washington, Oregon and coastal BC. Both main routes allow a day to drive between stays and use different arrival and departure airports.')}</p>
        <p>{t('优先看积雪厚度和开放雪道，再看新雪机会。假设通票剩余天数充足。预约余位、机票和住宿未核实。Alta 仅限双板，单板可改滑 Snowbird。', 'Depth and open terrain take priority over forecast snow. The plans assume sufficient pass days. Reservations, flights and lodging have not been checked. Alta is skiers only. Snowboarders can use Snowbird instead.')}</p>
      </div>
    </header>
    <div className="holiday-grid">
      <section className="detail">
        <h3>{t('12 座雪场的雪况与通票权益', 'Snow and pass access at 12 resorts')}</h3>
        <div className="table-scroll" tabIndex={0} role="region" aria-label={t('雪场排名', 'Resort rankings')}>
          <table>
            <thead><tr>
              <th scope="col">{t('雪场', 'Resort')}</th>
              <th scope="col">{t('积雪', 'Depth')} ({unit})<br />12/18</th>
              <th scope="col">{t('预计新雪', 'Forecast')} ({unit})<br />12/23–28</th>
              <th scope="col">{t('雪道开放', 'Runs open')}</th>
              <th scope="col">Ikon Full</th>
            </tr></thead>
            <tbody>{rows.map(([id, name, region, depth, snowfall, open, access, forecast, source], i) =>
              <tr key={id}>
                <th scope="row"><span>{i + 1}</span><a href={`#resorts/${id}`}>{name}</a> <small>{region}</small><small className="mobile-pass">{region} · {access}</small></th>
                <td><a href={source} aria-label={name + t(' 积雪 ', ' depth ') + amount(depth) + ' ' + unit}>{amount(depth)}</a>
                  <div className="depth-track"><div style={{ width: (Array.isArray(depth) ? depth[1] : depth) / 1.5 + '%' }} /></div>
                </td>
                <td><a href={`https://www.snow-maps.com/resort/${forecast}/`} aria-label={name + t(' 预计新雪 ', ' forecast ') + amount(snowfall) + ' ' + unit}>{amount(snowfall)}</a></td>
                <td>{open === null ? t('部分', 'Partial') : open + '%'}</td>
                <td>{access}</td>
              </tr>)}</tbody>
          </table>
        </div>
        <div className="holiday-notes">
          <p>{t('点击雪场看站内最新预报，点击数字查看雪深和降雪来源。各场测量海拔不同，积雪区间代表不同测点。', 'Select a resort for its latest forecast here. Depth and snowfall values link to their sources. Measurement elevations vary, and depth ranges span multiple stations.')}</p>
          <p>{t('预计新雪为 Snow Maps 山上逐日预报的合计约数。12/29–1/4 暂无可靠累计量。雪道开放率参考 ', 'New snow is an approximate sum of Snow Maps upper-mountain forecasts. Dec 29–Jan 4 is beyond the reliable window. Terrain data from ')}<a href="https://www.onthesnow.com/skireport">OnTheSnow</a>{t(' 和各场雪报。', ' and resort reports.')}</p>
          <p><a href="https://www.ikonpass.com/en/compare-passes">Ikon Full 2026/27</a> · {t('Alta 与 Snowbird 共用 7 天。Banff Sunshine、Lake Louise 和 Mt. Norquay 共用另一组 7 天。', 'Alta and Snowbird share 7 days. Banff Sunshine, Lake Louise and Mt. Norquay share a separate 7 days.')}</p>
        </div>
      </section>
      <section className="detail holiday-routes">
        <h3>{t('转场路线', 'Where to ski')}</h3>
        <section>
          <small>{t('首选 · 美国', 'First choice · USA')}</small>
          <h4>Utah → Jackson Hole</h4>
          <dl>
            <dt>12/23</dt><dd>{t('抵达盐湖城（SLC）', 'Arrive in Salt Lake City (SLC)')}</dd>
            <dt>12/24–25</dt><dd>Alta</dd>
            <dt>12/26–27</dt><dd>Snowbird</dd>
            <dt>12/28</dt><dd>Brighton</dd>
            <dt>12/29</dt><dd>Alta / Snowbird</dd>
            <dt>12/30</dt><dd>{t('开车去 Jackson，预留一天', 'Allow a day to drive to Jackson')}</dd>
            <dt>12/31–1/3</dt><dd>Jackson Hole</dd>
            <dt>1/4</dt><dd>{t('从 JAC 返程', 'Depart from JAC')}</dd>
          </dl>
          <p><a href="https://visitjacksonhole.com/plan/flights/regional-airports">{t('盐湖城机场到 Jackson 约 4.5 小时', 'SLC to Jackson takes about 4½ hours')}</a>{t('，冬季需多留时间。', ' in normal conditions. Allow extra time in winter. ')}<a href="https://www.jacksonhole.com/ikon-pass">{t('Jackson Hole 须逐日预约', 'Reserve each day at Jackson Hole')}</a>{t('。先查余位，再定住宿。约不到就改滑 Brighton 和 Solitude。', '. Check availability before booking lodging. If full, ski Brighton and Solitude instead.')}</p>
        </section>
        <section>
          <small>{t('追新雪 · 加拿大', 'Fresh snow option · Canada')}</small>
          <h4>Banff → Revelstoke</h4>
          <dl>
            <dt>12/23</dt><dd>{t('从 Calgary 前往 Banff', 'Calgary to Banff')}</dd>
            <dt>12/24–26</dt><dd>Banff Sunshine</dd>
            <dt>12/27–28</dt><dd>Lake Louise</dd>
            <dt>12/29</dt><dd>{t('转场 Revelstoke', 'Drive to Revelstoke')}</dd>
            <dt>12/30–1/3</dt><dd>Revelstoke</dd>
            <dt>1/4</dt><dd>{t('经 Kelowna 返程', 'Return via Kelowna')}</dd>
          </dl>
          <p>{t('Revelstoke 过去 7 天下了 39 cm，但高山地形仍未开放，12/18 仍须乘缆车下山。若周末实测新增至少 ', 'Revelstoke got 39 cm in the past week, but the alpine was still closed and required a gondola ride down on Dec 18. Consider Canada if the weekend brings at least ')}{amount(50)} {unit}{t(' 且更多地形开放，优先考虑这条路线。', ' and more terrain opens.')}</p>
        </section>
        <section>
          <small>{t('备选 · 美国', 'Alternative · USA')}</small>
          <h4>Jackson Hole → Big Sky</h4>
          <p>{t('两场各有 7 天。Big Sky 已开放七成雪道，但圣诞周的新雪信号弱，等预报转强再考虑北上。', 'Each resort allows 7 days. Big Sky has 70% of runs open but shows little snow over Christmas, so head north only if the forecast improves.')}</p>
        </section>
      </section>
    </div>
    <footer>
      <h3>{t('12/20–22 再看实际降雪', 'Recheck snowfall on Dec 20–22')}</h3>
      <p>{t('出发前的风暴可能改变排名。', 'Storms before the trip could change the ranking. ')}<a href="https://opensnow.com/dailysnow/canadian-rockies/post/45695">{t('加拿大落基山脉', 'The Canadian Rockies')}</a>{t(' 12/18–21 有一串降雪，累计约 30 cm，Lake Louise 和 Banff Sunshine 的开放范围可能扩大。', ' could get about 30 cm from Dec 18–21, which may open more terrain at Lake Louise and Banff Sunshine. ')}<a href="https://opensnow.com/dailysnow/jacksonhole/post/45718">Jackson Hole</a>{t(' 周末有一轮温暖湿重的雪，12/21 冷锋再带来降雪，圣诞节还有一轮机会。', ' gets dense snow this weekend, another round with a cold front on Dec 21 and a possible storm on Christmas. ')}<a href="https://opensnow.com/dailysnow/utah/post/45716">{t('犹他北部', 'Northern Utah')}</a>{t(' 12/21 起有轻粉雪，圣诞节前后可能再来一场。转场前再核对雪道、停车和道路情况。', ' should see light, cold snow from Dec 21 and possibly a storm around Christmas. Check terrain, parking and roads before switching resorts.')}</p>
    </footer>
  </article>
}
