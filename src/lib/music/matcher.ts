/**
 * 跨平台歌曲匹配算法
 *
 * 参考 BBPlayer 的 LCS 相似度算法（MIT License, Copyright 2025 Roitium）
 * 根据 ZTMusic 技术栈重新实现，调整权重以适配网易云 → B 站场景。
 *
 * 设计理念：
 * - 保留翻唱、改编等不同版本（用户可能更喜欢某些 UP 主的版本）
 * - 只过滤明显不相关的候选（如完全不同的歌曲）
 * - 通过版本一致性分数区分原唱与翻唱，而非直接拒绝
 */

export interface MatchCandidate {
  providerId: string
  sourceId: string | number
  title: string
  artist: string
  durationMs: number
  source?: string
}

export interface MatchResult {
  candidate: MatchCandidate
  score: number
  breakdown: {
    titleSimilarity: number
    artistSimilarity: number
    durationSimilarity: number
    versionConsistency: number
    sourceReliability: number
  }
  /** 版本类型标签，用于 UI 显示 */
  versionTag?: string
}

// ===== 文本标准化 =====

/**
 * 标准化歌曲标题
 * - Unicode NFC 标准化
 * - 转小写
 * - 移除常见装饰符号
 * - 可选：移除歌手名后缀
 */
export function normalizeTitle(title: string, options?: {
  removeArtist?: boolean
  knownArtists?: string[]
}): string {
  if (!title) return ''

  let normalized = title
    .normalize('NFC')
    .toLowerCase()
    .replace(/[　\s]+/g, ' ') // 空格标准化
    .replace(/[《》【】「」『』]/g, '') // 移除书名号
    .replace(/[,，、·・]+/g, ' ') // 标点符号标准化
    .trim()

  // 移除歌手名后缀（可选，用于核心标题提取）
  if (options?.removeArtist && options.knownArtists && options.knownArtists.length > 0) {
    for (const artist of options.knownArtists) {
      const normArtist = normalizeArtist(artist)
      if (!normArtist) continue

      // 匹配 "歌名 - 歌手" 或 "歌名 歌手"
      const escaped = normArtist.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
      const pattern = new RegExp(`[\\s\\-]+${escaped}$`, 'i')
      normalized = normalized.replace(pattern, '').trim()
    }
  }

  return normalized
}

/**
 * 标准化歌手名称
 */
export function normalizeArtist(name: string): string {
  if (!name) return ''

  return name
    .normalize('NFC')
    .toLowerCase()
    .replace(/[\s·・]/g, '')
    .replace(/^ft\.?|^feat\.?/i, '')
    .trim()
}

/**
 * 清理字符串，只保留字母、数字、汉字
 * （用于更激进的匹配）
 */
export function cleanString(str: string): string {
  return str.toLowerCase().replace(/[^\w一-龥]/g, '')
}

// ===== 相似度计算 =====

/**
 * 计算最长公共子序列（LCS）长度
 * 参考 BBPlayer 实现
 */
export function lcs(s1: string, s2: string): number {
  const m = s1.length
  const n = s2.length

  if (m === 0 || n === 0) return 0

  const dp: number[][] = []
  for (let i = 0; i <= m; i++) {
    dp[i] = new Array(n + 1).fill(0)
  }

  for (let i = 1; i <= m; i++) {
    for (let j = 1; j <= n; j++) {
      if (s1[i - 1] === s2[j - 1]) {
        dp[i]![j] = (dp[i - 1]![j - 1]!) + 1
      } else {
        dp[i]![j] = Math.max(dp[i - 1]![j]!, dp[i]![j - 1]!)
      }
    }
  }

  return dp[m]![n]!
}

/**
 * 计算归一化的 LCS 分数（0-1）
 */
export function lcsScore(s1: string, s2: string): number {
  if (s1.length === 0 || s2.length === 0) return 0
  const lcsLen = lcs(s1, s2)

  // 使用较长字符串的长度作为分母，惩罚长度不匹配
  return lcsLen / Math.max(s1.length, s2.length)
}

/**
 * Levenshtein 距离（编辑距离）
 */
export function levenshteinDistance(s1: string, s2: string): number {
  const m = s1.length
  const n = s2.length

  if (m === 0) return n
  if (n === 0) return m

  const dp: number[][] = []
  for (let i = 0; i <= m; i++) {
    dp[i] = [i]
  }
  for (let j = 1; j <= n; j++) {
    dp[0]![j] = j
  }

  for (let i = 1; i <= m; i++) {
    for (let j = 1; j <= n; j++) {
      const cost = s1[i - 1] === s2[j - 1] ? 0 : 1
      dp[i]![j] = Math.min(
        dp[i - 1]![j]! + 1,      // 删除
        dp[i]![j - 1]! + 1,      // 插入
        dp[i - 1]![j - 1]! + cost // 替换
      )
    }
  }

  return dp[m]![n]!
}

/**
 * 归一化的编辑距离分数（0-1）
 */
export function normalizedLevenshtein(s1: string, s2: string): number {
  if (s1.length === 0 || s2.length === 0) return 0
  if (s1 === s2) return 1

  const dist = levenshteinDistance(s1, s2)
  const maxLen = Math.max(s1.length, s2.length)

  return 1 - dist / maxLen
}

/**
 * 计算标题相似度
 * 移除歌手名后进行匹配，避免 "歌名 - 歌手" 格式影响分数
 */
export function computeTitleSimilarity(
  title1: string,
  title2: string,
  knownArtists?: string[]
): number {
  // 两个版本：保留原始标题 + 移除歌手名的核心标题
  const norm1 = normalizeTitle(title1)
  const norm2 = normalizeTitle(title2)

  const core1 = normalizeTitle(title1, { removeArtist: true, knownArtists })
  const core2 = normalizeTitle(title2, { removeArtist: true, knownArtists })

  // 核心标题完全相同 → 高分
  if (core1 === core2 && core1.length > 0) return 1.0

  // 原始标题完全相同 → 高分
  if (norm1 === norm2 && norm1.length > 0) return 1.0

  // 清理后精确匹配
  const clean1 = cleanString(core1)
  const clean2 = cleanString(core2)
  if (clean1 === clean2 && clean1.length > 0) return 0.98

  // LCS 分数（侧重子序列）
  const lcsVal = lcsScore(clean1, clean2)

  // Levenshtein 分数（侧重编辑距离）
  const levVal = normalizedLevenshtein(clean1, clean2)

  // 加权：LCS 60% + Levenshtein 40%
  return lcsVal * 0.6 + levVal * 0.4
}

/**
 * 计算歌手相似度（Jaccard + 编辑距离容错）
 */
export function computeArtistSimilarity(
  refArtists: string[],
  candArtists: string[]
): number {
  if (refArtists.length === 0 || candArtists.length === 0) return 0

  const refNormalized = refArtists.map(normalizeArtist).filter(Boolean)
  const candNormalized = candArtists.map(normalizeArtist).filter(Boolean)

  if (refNormalized.length === 0 || candNormalized.length === 0) return 0

  // 计算交集（允许小幅编辑距离）
  let matchCount = 0
  const matched = new Set<number>()

  for (const refArt of refNormalized) {
    for (let i = 0; i < candNormalized.length; i++) {
      if (matched.has(i)) continue

      const candArt = candNormalized[i]
      if (!candArt) continue

      if (refArt === candArt || levenshteinDistance(refArt, candArt) <= 2) {
        matchCount++
        matched.add(i)
        break
      }
    }
  }

  // Jaccard 相似度
  const union = new Set([...refNormalized, ...candNormalized]).size
  return matchCount / union
}

/**
 * 计算时长相似度
 * 调整阈值以适应翻唱、改编版本（可能时长差异较大）
 * ±5 秒内 → 1.0（原唱）
 * ±15 秒内 → 0.9（可能是略有差异的版本）
 * ±60 秒内 → 0.7（可能是改编版、加长版）
 * >60 秒 → 0.3（可能是合集中的一首，仍保留）
 */
export function computeDurationSimilarity(refMs: number, candMs: number): number {
  const diffSeconds = Math.abs(refMs - candMs) / 1000

  if (diffSeconds <= 5) return 1.0
  if (diffSeconds <= 15) return 0.9
  if (diffSeconds <= 60) return 0.7
  return 0.3  // 仍给予基础分，不直接拒绝
}

// ===== 版本识别 =====

interface VersionInfo {
  isLive: boolean
  isRemix: boolean
  isCover: boolean
  isInstrumental: boolean
  isAccelerated: boolean
  isSlowed: boolean
  isAcoustic: boolean
  isPiano: boolean
  isGuitar: boolean
}

/**
 * 提取歌曲版本标签
 */
export function extractVersion(title: string): VersionInfo {
  const lower = title.toLowerCase()

  return {
    isLive: /\blive\b|现场|演唱会/.test(lower),
    isRemix: /\bremix\b|混音|重混/.test(lower),
    isCover: /\bcover\b|翻唱|翻唱版|改编/.test(lower),
    isInstrumental: /\binstrumental\b|伴奏|纯音乐/.test(lower),
    isAccelerated: /加速|nightcore|sped\s*up/.test(lower),
    isSlowed: /slowed|减速|放慢/.test(lower),
    isAcoustic: /\bacoustic\b|原声|木吉他版/.test(lower),
    isPiano: /钢琴|piano/.test(lower),
    isGuitar: /吉他|guitar/.test(lower),
  }
}

/**
 * 生成版本标签（用于 UI 显示）
 */
export function generateVersionTag(version: VersionInfo): string | undefined {
  if (version.isLive) return 'Live'
  if (version.isRemix) return 'Remix'
  if (version.isCover) return '翻唱'
  if (version.isPiano) return '钢琴版'
  if (version.isGuitar) return '吉他版'
  if (version.isInstrumental) return '伴奏'
  if (version.isAccelerated) return '加速'
  if (version.isSlowed) return '减速'
  if (version.isAcoustic) return '原声'
  return undefined
}

/**
 * 检查版本一致性
 *
 * 新策略：不再严格惩罚版本差异，而是通过标签区分
 * - 相同版本 → 1.0
 * - 不同版本但都是有标签的版本 → 0.6（保留翻唱、改编等）
 * - 一个有版本标签一个没有 → 0.8（可能是标题不规范）
 */
export function checkVersionConsistency(refTitle: string, candTitle: string): number {
  const refVer = extractVersion(refTitle)
  const candVer = extractVersion(candTitle)

  const refKeys = Object.keys(refVer).filter(k => refVer[k as keyof VersionInfo])
  const candKeys = Object.keys(candVer).filter(k => candVer[k as keyof VersionInfo])

  // 都没有版本标签 → 认为是原唱
  if (refKeys.length === 0 && candKeys.length === 0) return 1.0

  // 都有版本标签且一致
  if (refKeys.length > 0 && candKeys.length > 0) {
    const intersection = refKeys.filter(k => candKeys.includes(k))
    if (intersection.length > 0) return 1.0

    // 都是版本，但不同版本（Live vs Remix）→ 仍然保留
    return 0.6
  }

  // 一个有标签一个没有 → 可能是标题不规范，但不严格惩罚
  return 0.8
}

/**
 * 检测标题是否为官方发布
 * 包含"官方"、"Official"、"MV"等关键词的视频更可靠
 */
export function isOfficialRelease(title: string): boolean {
  const lower = title.toLowerCase()
  return /官方|official|正版|authorized/.test(lower)
}

/**
 * 获取音源可靠性分数
 * 考虑 Provider 类型和是否为官方发布
 */
export function getSourceReliability(providerId: string, title: string = ''): number {
  let baseScore = 0.85  // B 站基础分

  switch (providerId) {
    case 'netease':
      return 1.0
    case 'bilibili':
      baseScore = 0.85
      break
    case 'local':
      return 1.0
    default:
      baseScore = 0.5
  }

  // 官方发布加分（+0.1，最高 1.0）
  if (isOfficialRelease(title)) {
    baseScore = Math.min(1.0, baseScore + 0.1)
  }

  return baseScore
}

// ===== 匹配主逻辑 =====

/**
 * 匹配歌曲
 *
 * 权重分配（调整后，更宽容）：
 * - 标题相似度：40%（提高权重，核心信号）
 * - 歌手相似度：25%（降低权重，翻唱版歌手不同）
 * - 时长相似度：10%（降低权重，改编版时长差异大）
 * - 版本一致性：20%（保留，用于区分版本）
 * - 音源可靠性：5%
 *
 * 新阈值（更宽容，保留更多候选）：
 * - ≥ 0.80：高置信度（自动匹配或首选）
 * - 0.60-0.79：中等置信度（显示为候选）
 * - 0.40-0.59：低置信度（需用户确认）
 * - < 0.40：拒绝
 */
export function matchSong(
  reference: {
    name: string
    artists: Array<{ name: string }>
    durationMs: number
  },
  candidates: MatchCandidate[],
): MatchResult[] {
  const results: MatchResult[] = []
  const knownArtists = reference.artists.map(a => a.name)

  for (const candidate of candidates) {
    const titleScore = computeTitleSimilarity(reference.name, candidate.title, knownArtists)
    const artistScore = computeArtistSimilarity(knownArtists, [candidate.artist])
    const durationScore = computeDurationSimilarity(reference.durationMs, candidate.durationMs)
    const versionScore = checkVersionConsistency(reference.name, candidate.title)
    const sourceScore = getSourceReliability(candidate.providerId, candidate.title)

    const totalScore =
      titleScore * 0.40 +
      artistScore * 0.25 +
      durationScore * 0.10 +
      versionScore * 0.20 +
      sourceScore * 0.05

    // 提取版本标签
    const version = extractVersion(candidate.title)
    const versionTag = generateVersionTag(version)

    results.push({
      candidate,
      score: totalScore,
      breakdown: {
        titleSimilarity: titleScore,
        artistSimilarity: artistScore,
        durationSimilarity: durationScore,
        versionConsistency: versionScore,
        sourceReliability: sourceScore,
      },
      versionTag,
    })
  }

  // 按分数降序排序
  return results.sort((a, b) => b.score - a.score)
}

/**
 * 根据分数判断匹配策略
 * 新阈值：更宽容，保留更多候选
 */
export function getMatchStrategy(score: number): 'high' | 'medium' | 'low' | 'reject' {
  if (score >= 0.80) return 'high'      // 高置信度
  if (score >= 0.60) return 'medium'    // 中等置信度
  if (score >= 0.40) return 'low'       // 低置信度
  return 'reject'                        // 拒绝
}
