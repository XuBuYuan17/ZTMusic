// ===== 播放器常量 =====

import type { SongId } from '../types/music.ts'

export const PLAYBACK = {
  /** 快速出声超时 (ms) */
  FAST_TIMEOUT: 3500,
  /** Fallback URL 获取超时 (ms) */
  FALLBACK_TIMEOUT: 5000,
  /** 播放进度保存间隔 (ms) */
  SAVE_INTERVAL: 3000,
  /** 恢复播放时 seek 延迟 (ms) */
  RESTORE_DELAY: 80,
  /** 自动切歌延迟 (ms) */
  ADVANCE_DELAY: 80,
  /** 播放失败后跳下一首的间隔 (ms)。比自然播完长，避免整列连续失败时像卡一样瞬间刷完 */
  FAILURE_ADVANCE_DELAY: 900,
  /** 连续失败多少首之后停止自动跳歌，把错误明确报给用户（防整列不可播时无限跳） */
  MAX_CONSECUTIVE_PLAY_FAILURES: 3,
  /** 等待 fallback 填充的超时 (ms) */
  FALLBACK_WAIT_TIMEOUT: 3000,
  /** 原生媒体位置同步阈值 (s):SMTC/MPRIS 时间轴,0.5s 供逐字歌词同步 */
  NATIVE_POSITION_THRESHOLD: 0.5,
  /** MPRIS 媒体键轮询间隔 (ms) */
  NATIVE_POLL_INTERVAL: 500,
  /**
   * 进度条重绘间隔 (ms)。760px 宽的进度条整轨只走 760px，100ms 一步约 0.4px，
   * 肉眼无感；按刷新率逐帧写 transform 会连带整屏 backdrop-filter 每帧重新光栅。
   */
  PROGRESS_PAINT_INTERVAL: 100,
  /** 歌词静止后的巡检间隔 (ms)，仅用于等下一句切换，不再逐帧重排整棵歌词 */
  LYRICS_IDLE_POLL_INTERVAL: 100,
  /**
   * 间奏点重绘间隔 (ms)。呼吸项是 sin(挂钟)，永不收敛，逐帧写会让歌词循环被顶在
   * 满刷新率（实测 377 次 style 写入/秒，占全部 DOM 变更 95%）；1.8s 周期的脉动降到 15Hz 无感。
   */
  LYRIC_DOT_INTERVAL: 66,
}

export const LIMITS = {
  /** 队列最大容量 */
  MAX_QUEUE: 500,
  /** 播放历史最大条数 */
  MAX_HISTORY: 200,
  /** 预取缓存最大条目 */
  MAX_PREFETCH: 10,
}

/**
 * 音质优先级（索引越小音质越好）。
 * 保持 string[] 而非 QualityLevel[]：链路里还会出现 'standard+unblock' 这类派生 level。
 */
export { QUALITY_ORDER } from '../player/quality.ts'

export const ERROR_MESSAGES = {
  NO_URL: '当前歌曲暂无可用音源',
  PLAY_FAILED: '播放失败，请重试',
  NETWORK_ERROR: '网络连接失败',
  VIP_TRIAL: '当前歌曲为 VIP 专享，播放的是试听片段',
  VIP_TRIAL_SYNCING: '当前歌曲只能试听，会员状态同步后可再试一次',
  VIP_TRIAL_ACCOUNT: '当前账号未开通 VIP，正在播放试听片段',
  VIP_TRIAL_LIMITED: '会员账号仍只获取到试听片段，可能是版权或接口限制',
  COOKIE_EXPIRED: '登录已过期，请重新登录后播放完整歌曲',
}

/** localStorage 键名 */
export const STORAGE_KEYS = {
  PLAYER_ID: 'player_id',
  PLAYER_IDENTITY: 'player_identity',
  PLAYER_TITLE: 'player_title',
  PLAYER_ARTIST: 'player_artist',
  PLAYER_COVER: 'player_cover',
  PLAYER_DURATION: 'player_duration',
  PLAYER_TIME: 'player_time',
  PLAYER_QI: 'player_qi',
  PLAYER_QUEUE: 'player_queue',
  PLAYER_SHUFFLE: 'player_shuffle',
  VOLUME: 'volume',
  MODE: 'mode',
  PREFERRED_QUALITY: 'preferred_quality',
  RESTORE_SESSION: 'restore_session',
  LOCAL_HISTORY: 'local_history',
}

/** 网易云音乐官方 fallback URL 模板 */
export const FALLBACK_URL_TEMPLATE = (id: SongId): string =>
  `https://music.163.com/song/media/outer/url?id=${id}.mp3`
