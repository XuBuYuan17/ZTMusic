// Keep the old stored key/value so settings migration maps all retired backgrounds
// to the one shared, automatic cover-color background. No theme selector remains.
export const BACKGROUND_PRESETS = [{ value: 'aurora', label: '默认' }] as const
export const BACKGROUND_MOTION = [
  { value: 'off', label: '静止' }, { value: 'slow', label: '舒缓' }, { value: 'full', label: '动态' },
] as const
export type BackgroundMotion = typeof BACKGROUND_MOTION[number]['value']
export function normalizeBackgroundMotion(value: string): BackgroundMotion {
  return BACKGROUND_MOTION.find(p => p.value === value)?.value ?? 'slow'
}
