import { test } from 'node:test'
import assert from 'node:assert/strict'
import { compareKey, compareLimit, readCompare, saveCompare } from '../src/compareList.ts'
import { defaultFavorites } from '../src/favorites.ts'

const ids = new Set([...defaultFavorites, 'stowe', 'custom-a'])
const values = new Map<string, string>()
const storage = () => ({ getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => values.set(key, value) })

test('the homepage uses the existing comparison, including an empty list, before any legacy selection', () => {
  const read = () => readCompare(storage, ids, defaultFavorites).ids
  assert.deepEqual(read(), ['alta', 'snowbird', 'niseko', 'chamonix'])
  const legacy = '["stowe","missing","custom-a","stowe"]'
  values.set('snow-favorites', legacy)
  assert.deepEqual(read(), ['stowe', 'custom-a'])
  saveCompare(['niseko'], storage)
  assert.deepEqual(read(), ['niseko'])
  saveCompare([], storage)
  assert.deepEqual(read(), [])
  assert.equal(values.get('snow-favorites'), legacy)
})

test('the comparison limit also applies to imported lists', () => {
  const list = Array.from({ length: compareLimit + 1 }, (_, i) => String(i))
  const store = () => ({ getItem: (key: string) => key === compareKey ? null : JSON.stringify(list), setItem() {} })
  assert.deepEqual(readCompare(store, new Set(list), []).ids, list.slice(0, compareLimit))
})
