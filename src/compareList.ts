import { t } from './i18n.ts'

export const compareKey = 'snow-compare'
export const compareLimit = 30
type StorageAccess = () => Pick<Storage, 'getItem' | 'setItem'>

export const validCompare = (ids: unknown, validIds: Set<string>): ids is string[] =>
  Array.isArray(ids) && ids.length <= compareLimit && new Set(ids).size === ids.length && ids.every(id => typeof id === 'string' && validIds.has(id))

export function readCompare(storage: StorageAccess, validIds: Set<string>, defaults: string[]): { ids: string[]; error: string | null } {
  try {
    const store = storage()
    const raw = store.getItem(compareKey) ?? store.getItem('snow-favorites')
    const parsed: unknown = raw === null ? defaults : JSON.parse(raw)
    if (!Array.isArray(parsed)) throw new Error('invalid comparison list')
    const ids = [...new Set(parsed)].filter((id): id is string => typeof id === 'string' && validIds.has(id)).slice(0, compareLimit)
    return { ids, error: null }
  } catch {
    return { ids: [], error: t('无法读取本机对比清单，请检查浏览器存储。', 'Could not read the comparison list. Check your browser storage.') }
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
