import assert from 'node:assert/strict'
import { trackIdentity, sameTrack, findRestoredTrack } from './track-identity.ts'
import { compactTrack, resolveQueueSelection, createShuffleState } from './queue.ts'
const online = { id: 42 }
const local = { id: '42', source: 'local' as const }
const webdav = { id: '42', source: 'webdav' as const }
assert.equal(sameTrack(online, { id: '42', source: 'online' }), true)
assert.equal(sameTrack(online, local), false)
assert.equal(sameTrack(local, webdav), false)
assert.equal(sameTrack({ id: '9007199254740993' }, { id: '9007199254740992' }), false)
assert.equal(sameTrack(null, null), false)
assert.equal(findRestoredTrack([online, local, webdav], 2, 42), webdav)
assert.equal(findRestoredTrack([online, local, webdav], -1, 42), null)
assert.equal(findRestoredTrack([online, local, webdav], 0, 42, trackIdentity(local)), local)
assert.equal(findRestoredTrack([online], 0, 42, trackIdentity(local)), null)
assert.equal(findRestoredTrack([online], 0, 99), null)
const queue = [compactTrack(online)!, compactTrack(local)!]
assert.equal(resolveQueueSelection(queue, createShuffleState(), compactTrack({ id: '42' })!, 0, 'list').state, null)
assert.equal(resolveQueueSelection(queue, createShuffleState(), compactTrack(local)!, 0, 'list').state?.queue[0]?.source, 'local')
console.log('track identity: provider isolation, string IDs and restore selection passed')
