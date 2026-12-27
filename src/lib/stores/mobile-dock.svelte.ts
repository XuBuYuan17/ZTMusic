import { DEFAULT_MOBILE_DOCK, normalizeMobileDock, toggleDockTab, moveDockTab, type DockTabId, type MobileDockConfig } from '../settings/mobile-dock.ts'
import { REMOTE_SETTINGS_EVENT, notifySettingChanged } from '../utils/setting-events.ts'

const KEY = 'mobile_dock_config'
function load(): MobileDockConfig {
  try { return normalizeMobileDock(JSON.parse(localStorage.getItem(KEY) || 'null')) }
  catch { return normalizeMobileDock(DEFAULT_MOBILE_DOCK) }
}

let config = $state<MobileDockConfig>(load())
let error = $state('')
function save(next: MobileDockConfig): void {
  try {
    localStorage.setItem(KEY, JSON.stringify(next))
    config = next
    error = ''
    notifySettingChanged(KEY)
  } catch { error = '设置保存失败，请检查存储空间' }
}

if (typeof window !== 'undefined') {
  window.addEventListener(REMOTE_SETTINGS_EVENT, (event) => {
    const prefs = (event as CustomEvent<{ mobileDock?: unknown }>).detail
    if (!prefs?.mobileDock) return
    config = normalizeMobileDock(prefs.mobileDock)
    try { localStorage.setItem(KEY, JSON.stringify(config)) } catch {}
    error = ''
  })
}

export const mobileDock = {
  get config() { return config },
  get error() { return error },
  setLayout(layout: MobileDockConfig['layout']) { save(normalizeMobileDock({ ...config, layout })) },
  setLabels(labels: boolean) { save(normalizeMobileDock({ ...config, labels })) },
  toggleTab(id: DockTabId) { const next = toggleDockTab(config, id); if (next) save(next) },
  moveTab(id: DockTabId, target: DockTabId) { const next = moveDockTab(config, id, target); if (next) save(next) },
  setIcon(id: DockTabId, icon: string) { save(normalizeMobileDock({ ...config, icons: { ...config.icons, [id]: icon } })) },
  reset() { save(normalizeMobileDock(DEFAULT_MOBILE_DOCK)) },
}
