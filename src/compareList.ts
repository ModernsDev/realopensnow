import { t } from './i18n.ts'

export const compareKey = 'snow-compare'
export const compareLimit = 30
type StorageAccess = () => Pick<Storage, 'getItem' | 'setItem'>

export const validCompare = (ids: unknown, validIds: Set<string>): ids is string[] =>
  Array.isArray(ids) && ids.length <= compareLimit && new Set(ids).size === ids.length && ids.every(id => typeof id === 'string' && validIds.has(id))

export function readCompare(storage: StorageAccess, validIds: Set<string>, seed: string[]): string[] {
  try {
    const raw = storage().getItem(compareKey)
    if (raw === null) return seed.slice(0, compareLimit)
    const parsed: unknown = JSON.parse(raw)
    return Array.isArray(parsed) ? [...new Set(parsed)].filter((id): id is string => typeof id === 'string' && validIds.has(id)).slice(0, compareLimit) : []
  } catch {
    return seed.slice(0, compareLimit)
  }
}

export function saveCompare(ids: string[], storage: StorageAccess): string | null {
  try {
    storage().setItem(compareKey, JSON.stringify(ids))
    return null
  } catch {
    return t('无法保存对比清单；刷新后可能丢失。', 'Could not save the comparison list; it may be lost on reload.')
  }
}
