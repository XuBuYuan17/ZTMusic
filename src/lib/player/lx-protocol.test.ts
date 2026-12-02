import assert from 'node:assert/strict'
import { parseLxDeclarations, parseLxScriptInfo } from './lx-protocol.ts'

const script = '\uFEFF/**\n * @name 示例音源\n * @version 1.0\n * @description 测试\n */\nconst lx = globalThis.lx'
assert.deepEqual(parseLxScriptInfo(script), {
  name: '示例音源', description: '测试', version: '1.0', author: '', homepage: '',
})
assert.throws(() => parseLxScriptInfo('const x = 1'), /元数据/)
assert.throws(() => parseLxScriptInfo('/** @version 1 */'), /名称/)
assert.equal(parseLxScriptInfo('/*!\n * @name 兼容音源\n */').name, '兼容音源')

const wy = { name: '网易', type: 'music', actions: ['musicUrl'], qualitys: ['128k', '320k', 'flac', 'flac24bit'] }
assert.deepEqual(parseLxDeclarations({ sources: { wy } }), { wy })
assert.deepEqual(parseLxDeclarations({ sources: { wy: { ...wy, actions: ['musicUrl', 'health'], qualitys: ['128k', 'other'] } } }).wy?.actions, ['musicUrl'])
assert.deepEqual(parseLxDeclarations({ sources: { wy: { ...wy, actions: ['musicUrl', 'health'], qualitys: ['128k', 'other'] } } }).wy?.qualitys, ['128k'])
assert.deepEqual(parseLxDeclarations({ status: true, sources: { local: { type: 'music', actions: ['musicUrl', 'pic'], qualitys: [] } } }), {
  local: { name: '', type: 'music', actions: ['musicUrl', 'pic'], qualitys: [] },
})
assert.deepEqual(parseLxDeclarations({ sources: { local: { type: 'music', actions: ['lyric'], qualitys: [] } } }).local?.actions, ['lyric'])
assert.throws(() => parseLxDeclarations({ status: false, sources: { wy } }), /初始化失败/)
assert.throws(() => parseLxDeclarations({ sources: { wy: { ...wy, qualitys: ['unknown'] } } }), /音质/)
assert.throws(() => parseLxDeclarations({ sources: { wy: { ...wy, actions: ['lyric'] } } }), /操作/)
assert.throws(() => parseLxDeclarations({ sources: { other: wy } }), /受支持/)
assert.throws(() => parseLxDeclarations({ sources: [] }), /平台/)
console.log('LX protocol metadata and declarations: passed')
