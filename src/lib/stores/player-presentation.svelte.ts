import { getSetting, setSetting } from '../utils/settings.ts'
import { normalizeBackgroundMotion, type BackgroundMotion } from '../player-background/presets.ts'

export type PlayerTheme = 'card' | 'vinyl'

export const PLAYER_THEME_OPTIONS = [
  { value: 'card', label: '卡片封面', icon: 'music' },
  { value: 'vinyl', label: '黑胶唱片', icon: 'disc' },
] as const

export const playerPresentation = $state<{ theme: PlayerTheme; showTranslation: boolean; backgroundMotion: BackgroundMotion }>({
  theme: 'card',
  showTranslation: true,
  backgroundMotion: normalizeBackgroundMotion(getSetting('player_background_motion','slow')),
})

export function setPlayerBackgroundMotion(value: BackgroundMotion) { playerPresentation.backgroundMotion = normalizeBackgroundMotion(setSetting('player_background_motion',value)) }
