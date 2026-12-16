import { defaultRange, timeline } from './weather.ts'

export type ForecastRange = [number, number]
const key = 'snow-forecast-range'
const pendingKey = (userId: string) => `${key}:pending:${userId}`
type StorageAccess = () => Pick<Storage, 'getItem' | 'setItem' | 'removeItem'>
export const validForecastRange = (input: unknown): input is ForecastRange => Array.isArray(input) && input.length === 2 &&
  input.every(n => Number.isInteger(n) && n >= timeline.min && n <= timeline.max) && input[0] <= input[1]
function readRange(storage: StorageAccess, name: string): ForecastRange | undefined {
  try {
    const parsed: unknown = JSON.parse(storage().getItem(name) ?? 'null')
    if (validForecastRange(parsed)) return parsed
  } catch {}
}

export const readForecastRange = (storage: StorageAccess) => readRange(storage, key) ?? defaultRange
export const pendingForecastRange = (userId: string, storage: StorageAccess) => readRange(storage, pendingKey(userId))

export function saveForecastRange(range: ForecastRange, storage: StorageAccess, userId?: string) {
  const value = JSON.stringify(range)
  storage().setItem(key, value)
  if (userId) storage().setItem(pendingKey(userId), value)
}

export function confirmForecastRange(userId: string, range: ForecastRange, storage: StorageAccess) {
  const name = pendingKey(userId)
  if (storage().getItem(name) === JSON.stringify(range)) storage().removeItem(name)
}
