type Schedule = {
  source: string
  from: string
  through: string
  hours: (date: string) => [number, number]
}

const weekend = (date: string) => [0, 6].includes(new Date(date).getUTCDay())
const winter = { from: '2026-12-01', through: '2027-03-31' }
const aspen = (mountain: string, from: string, through: string): Schedule => ({
  source: `https://www.aspensnowmass.com/four-mountains/${mountain}/lift-status`,
  from, through, hours: () => [9, 15.5],
})

export const schedules: Record<string, Schedule> = {
  alta: {
    source: 'https://www.alta.com/about',
    from: '2026-11-25', through: '2027-04-25', hours: () => [9.25, 16.5],
  },
  snowbird: {
    source: 'https://www.skiutah.com/members/snowbird/snowreport',
    ...winter, hours: () => [9, 16],
  },
  niseko: {
    source: 'https://www.grand-hirafu.jp/datas/media/grand-hirafu/26.12.2shimjukuevents#page=4',
    from: '2026-11-28', through: '2027-05-05',
    hours: date => [8.5, date >= '2026-12-12' && date <= '2027-03-22' ? 19 : 16.5],
  },
  chamonix: {
    source: 'https://domaineschamonix.montblancnaturalresort.com/fr/horaires-tarifs/grands-montets',
    from: '2026-12-05', through: '2027-02-05', hours: () => [9, 16.75],
  },
  killington: {
    source: 'https://killington.com/mountain-report',
    ...winter, hours: date => {
      const peak = (date >= '2026-12-25' && date <= '2027-01-03') || date === '2027-01-18' || date === '2027-02-15'
      return [weekend(date) || peak ? 8 : 9, 16]
    },
  },
  stowe: {
    source: 'https://www.stowe.com/explore-the-resort/about-the-resort/hours-of-operation.aspx',
    ...winter, hours: () => [8, 16],
  },
  'ca-bc-whistler-blackcomb': {
    source: 'https://www.whistlerblackcomb.com/explore-the-resort/about-the-resort/hours-of-operation.aspx',
    from: '2026-11-20', through: '2027-05-16',
    hours: date => [date < '2027-02-13' ? 9 : 8.5, date < '2027-01-16' ? 15.5 : 16],
  },
  'us-co-aspen-mountain': aspen('aspen-mountain', '2026-11-26', '2027-04-18'),
  'us-co-aspen-highlands': aspen('aspen-highlands', '2026-12-12', '2027-04-11'),
  'us-co-aspen-snowmass': aspen('snowmass', '2026-11-26', '2027-04-11'),
  'us-co-buttermilk': aspen('buttermilk', '2026-12-12', '2027-04-04'),
  'us-co-vail': {
    source: 'https://www.vail.com/explore-the-resort/about-the-resort/hours-of-operation.aspx',
    ...winter, hours: () => [8.5, 15.5],
  },
  'us-co-breckenridge-ski-resort': {
    source: 'https://www.breckenridge.com/explore-the-resort/about-the-resort/hours-of-operation',
    ...winter, hours: () => [8.5, 16],
  },
  'us-co-winter-park-resort': {
    source: 'https://blog.winterparkresort.com/whats-new-at-winter-park-resort-for-the-2026-27-winter-season/',
    ...winter, hours: date => [date >= '2026-12-05' && weekend(date) ? 8 : 9, 16],
  },
  'us-ut-park-city-mountain-resort': {
    source: 'https://www.parkcitymountain.com/explore-the-resort/about-the-resort/hours-of-operation',
    from: '2026-11-25', through: '2027-04-19', hours: () => [9, 16],
  },
  'us-ut-snowbasin-resort': {
    source: 'https://www.snowbasin.com/the-mountain/mountain-report/?season=winter',
    ...winter, hours: () => [9, 16],
  },
  'us-ut-deer-valley-resort': {
    source: 'https://www.deervalley.com/explore-the-mountain/~/link.aspx?_id=44E23A5DBAF24DD0A8CF89584D40E93B&_z=z',
    ...winter, hours: () => [9, 16],
  },
}

export function liftHours(resort: string, date: string) {
  const schedule = schedules[resort]
  if (!schedule || date < schedule.from || date > schedule.through) return
  const [open, close] = schedule.hours(date)
  return { open, close, source: schedule.source }
}
