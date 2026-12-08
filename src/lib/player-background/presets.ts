export const BACKGROUND_PRESETS = [
  { value: 'aurora', label: '流体极光', preview: 'radial-gradient(ellipse at 10% 10%, #965667, transparent 70%), linear-gradient(135deg,#303a57,#18232e)' },
  { value: 'cinema', label: '电影光影', preview: 'radial-gradient(ellipse at 24% 24%,#8b7258,#26332f 65%,#15191b)' },
  { value: 'paper', label: '纸页', preview: 'linear-gradient(135deg,#f7f1e6,#e6ddcc)' },
  { value: 'spotlight', label: '深夜舞台', preview: 'radial-gradient(ellipse at 25% 50%,#735039,#101012 70%)' },
  { value: 'atmosphere', label: '呼吸色场', preview: 'radial-gradient(ellipse at 80% 20%,#6d8581,#263b4b 70%)' },
  { value: 'orb', label: '灵球', preview: 'radial-gradient(circle at 36% 45%, #8898af 0%, #465c7a 30%, transparent 32%), radial-gradient(circle at 64% 56%, #996879 0%, #533f5d 34%, transparent 36%), radial-gradient(circle at 90% 12%,#536f72,transparent 50%), #202632' },
  { value: 'minimal', label: '纯净', preview: 'linear-gradient(135deg,#151517,#151517)' },
] as const
export type BackgroundPreset = typeof BACKGROUND_PRESETS[number]['value']
export function usesCoverPalette(preset: BackgroundPreset): boolean {
  return preset !== 'paper' && preset !== 'minimal'
}
export const BACKGROUND_MOTION = [
  { value: 'off', label: '静止' }, { value: 'slow', label: '舒缓' }, { value: 'full', label: '动态' },
] as const
export type BackgroundMotion = typeof BACKGROUND_MOTION[number]['value']
export function normalizeBackground(value: string): BackgroundPreset {
  return BACKGROUND_PRESETS.find(p => p.value === value)?.value ?? 'aurora'
}
export function normalizeBackgroundMotion(value: string): BackgroundMotion {
  return BACKGROUND_MOTION.find(p => p.value === value)?.value ?? 'slow'
}
