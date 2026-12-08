import assert from 'node:assert/strict'
import { buildExpandedDockItems, buildDockItems, DEFAULT_MOBILE_DOCK, moveDockTab, normalizeMobileDock, toggleDockTab } from './mobile-dock.ts'

assert.deepEqual(normalizeMobileDock(null), DEFAULT_MOBILE_DOCK)
assert.deepEqual(normalizeMobileDock({ layout: 'bad', labels: 'false', tabs: ['bogus', 'search', 'search'], icons: { search: 'bogus', library: 'grid' } }), { layout: 'classic', labels: true, tabs: ['search', 'settings'], icons: { library: 'grid' } })
assert.deepEqual(normalizeMobileDock({ tabs: [] }).tabs, ['explore', 'settings'])
assert.deepEqual(normalizeMobileDock({ tabs: ['recent', 'localMusic', 'search', 'library', 'settings'] }).tabs, ['recent', 'localMusic', 'search', 'settings'])
assert.equal(toggleDockTab(DEFAULT_MOBILE_DOCK, 'recent'), null, 'four visible navigation entries is the limit')
assert.equal(toggleDockTab(DEFAULT_MOBILE_DOCK, 'settings'), null, 'settings must stay reachable')
const moved = moveDockTab(DEFAULT_MOBILE_DOCK, 'settings', 'search')!
assert.deepEqual(moved.tabs, ['explore', 'settings', 'search', 'library'])
assert.deepEqual(normalizeMobileDock(moved).tabs, moved.tabs, 'normalization preserves settings position')
assert.deepEqual(toggleDockTab(moved, 'library')!.tabs, ['explore', 'settings', 'search'])
assert.deepEqual(buildDockItems(toggleDockTab(moved, 'library')!).map(item => item.id), ['explore', 'settings', 'search'])
assert.equal(moveDockTab(moved, 'recent', 'search'), null)
const smaller = toggleDockTab(DEFAULT_MOBILE_DOCK, 'search')!
assert.deepEqual(smaller.tabs, ['explore', 'library', 'settings'])
assert.deepEqual(toggleDockTab(smaller, 'recent')!.tabs, ['explore', 'library', 'recent', 'settings'])
assert.equal(toggleDockTab(normalizeMobileDock({ tabs: ['explore'] }), 'explore'), null, 'at least one other entry remains')
assert.deepEqual(buildDockItems(DEFAULT_MOBILE_DOCK).map(item => item.id), ['explore', 'search', 'library', 'settings'])
assert.deepEqual(buildDockItems(smaller).map(item => item.id), ['explore', 'library', 'settings'], 'hidden pages do not add a more button')
assert.equal(buildDockItems(normalizeMobileDock({ tabs: ['library'], icons: { library: 'grid' } }))[0]?.icon, 'grid')
console.log('Mobile dock: normalization, icon choices, count limits and settings access passed')

for (const layout of ['classic', 'floating'] as const) {
  const config = normalizeMobileDock({ layout, labels: false, tabs: ['recent', 'settings', 'library'], icons: { recent: 'clock', library: 'grid', localMusic: 'folder' } })
  const expanded = buildExpandedDockItems(config)
  assert.deepEqual(expanded.map(item => item.id), ['recent', 'settings', 'library', 'explore', 'search', 'localMusic'])
  assert.equal(expanded[0]?.icon, 'clock')
  assert.equal(expanded[2]?.icon, 'grid')
  assert.equal(expanded.at(-1)?.icon, 'folder')
  assert.deepEqual(buildDockItems(config).map(item => item.id), config.tabs)
}
