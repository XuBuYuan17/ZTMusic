import assert from 'node:assert/strict'
import { isSelectedLxSourceCurrent, loadLxSources, removeLxSource, saveLxSource, selectLxSource, setLxSourceEnabled, setLxSourceHosts } from './lx-sources.ts'

const data = new Map<string, string>()
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
  getItem: (key: string) => data.get(key) ?? null,
  setItem: (key: string, value: string) => data.set(key, value),
} })
const script = '/**\n * @name 测试源\n * @version 1\n */\n'
const initialization = { sources: { wy: { type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } } }
const input = { id: 'source-1', url: 'https://example.test/source.js', script, initialization }
assert.equal(saveLxSource(input).sources[0]?.enabled, false)
assert.throws(() => selectLxSource(input.id), /未启用/)
setLxSourceEnabled(input.id, true)
selectLxSource(input.id)
assert.equal(loadLxSources().selectedId, input.id)
assert.throws(() => saveLxSource({ ...input, script: 'bad' }), /元数据/)
assert.equal(loadLxSources().sources[0]?.script, script, 'failed update keeps previous script')
assert.throws(() => saveLxSource({ ...input, url: 'http://example.test/' }), /HTTPS/)
assert.throws(() => saveLxSource({ ...input, initialization: { sources: {} } }), /受支持/)
assert.throws(() => saveLxSource({ ...input, script: script + 'a'.repeat(1024 * 1024) }), /大小/)
const savedSetItem = localStorage.setItem
localStorage.setItem = () => { throw new Error('quota') }
assert.throws(() => setLxSourceEnabled(input.id, false), /保存失败/)
assert.equal(loadLxSources().selectedId, input.id)
localStorage.setItem = savedSetItem
setLxSourceEnabled(input.id, false)
assert.equal(loadLxSources().selectedId, null)
removeLxSource(input.id)
assert.equal(loadLxSources().sources.length, 0)
const activated = saveLxSource({ ...input, activate: true })
assert.equal(activated.selectedId, input.id)
assert.equal(activated.sources[0]?.enabled, true)
assert.equal(isSelectedLxSourceCurrent(activated.sources[0]!), true)
setLxSourceHosts(input.id, ['api.example.com'])
assert.equal(isSelectedLxSourceCurrent(activated.sources[0]!), false, 'changed permissions invalidate an older source snapshot')
console.log('LX source configuration: passed')
