export const SETTING_CHANGED_EVENT = 'zheting:setting-changed'
export const REMOTE_SETTINGS_EVENT = 'zheting:remote-settings-applied'

export function notifySettingChanged(key: string): void {
  if (typeof window === 'undefined' || typeof window.dispatchEvent !== 'function' || typeof CustomEvent !== 'function') return
  window.dispatchEvent(new CustomEvent(SETTING_CHANGED_EVENT, { detail: key }))
}
