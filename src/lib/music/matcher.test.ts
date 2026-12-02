/**
 * 匹配算法单元测试
 *
 * 运行：node --experimental-strip-types src/lib/music/matcher.test.ts
 */

import {
  normalizeTitle,
  normalizeArtist,
  cleanString,
  lcs,
  lcsScore,
  levenshteinDistance,
  computeTitleSimilarity,
  computeArtistSimilarity,
  computeDurationSimilarity,
  extractVersion,
  checkVersionConsistency,
  generateVersionTag,
  matchSong,
  getMatchStrategy,
} from './matcher.ts'

function assert(condition: boolean, message: string): void {
  if (!condition) {
    console.error(`❌ FAIL: ${message}`)
    process.exit(1)
  }
}

function assertClose(actual: number, expected: number, tolerance: number, message: string): void {
  if (Math.abs(actual - expected) > tolerance) {
    console.error(`❌ FAIL: ${message}`)
    console.error(`   Expected: ${expected}, Got: ${actual}, Tolerance: ${tolerance}`)
    process.exit(1)
  }
}

// ===== 文本标准化测试 =====

console.log('测试文本标准化...')

assert(normalizeTitle('《告白气球》') === '告白气球', '移除书名号')
assert(normalizeTitle('七里香  (Live)') === '七里香 (live)', '保留括号内容（版本识别用）')
assert(normalizeTitle('稻香【HD】') === '稻香hd', '移除方括号')
assert(
  normalizeTitle('告白气球 - 周杰伦', { removeArtist: true, knownArtists: ['周杰伦'] }) === '告白气球',
  '移除歌手后缀'
)
assert(
  normalizeTitle('告白气球 周杰伦', { removeArtist: true, knownArtists: ['周杰伦'] }) === '告白气球',
  '移除歌手后缀（无分隔符）'
)

assert(normalizeArtist('周杰伦·蔡依林') === '周杰伦蔡依林', '移除歌手名分隔符')
assert(normalizeArtist('Ft. Eminem') === 'eminem', '移除 Ft. 前缀')

assert(cleanString('Hello 世界 123!') === 'hello世界123', '只保留字母数字汉字')

console.log('✅ 文本标准化通过')

// ===== LCS 测试 =====

console.log('测试 LCS...')

assert(lcs('abc', 'abc') === 3, 'LCS 完全相同')
assert(lcs('abc', 'axbc') === 3, 'LCS 插入字符')
assert(lcs('abc', 'xyz') === 0, 'LCS 无公共子序列')
assert(lcs('', 'abc') === 0, 'LCS 空字符串')

assertClose(lcsScore('告白气球', '告白气球'), 1.0, 0.01, 'LCS 分数相同')
assertClose(lcsScore('告白气球', '告白'), 0.5, 0.01, 'LCS 分数子串')

console.log('✅ LCS 通过')

// ===== Levenshtein 距离测试 =====

console.log('测试 Levenshtein 距离...')

assert(levenshteinDistance('abc', 'abc') === 0, '编辑距离相同')
assert(levenshteinDistance('abc', 'ab') === 1, '编辑距离删除')
assert(levenshteinDistance('abc', 'abcd') === 1, '编辑距离插入')
assert(levenshteinDistance('abc', 'axc') === 1, '编辑距离替换')

console.log('✅ Levenshtein 距离通过')

// ===== 标题相似度测试 =====

console.log('测试标题相似度...')

assertClose(
  computeTitleSimilarity('告白气球', '告白气球'),
  1.0, 0.01, '完全相同'
)

assertClose(
  computeTitleSimilarity('《告白气球》', '告白气球'),
  0.98, 0.05, '清理后相同'
)

// 重要：带歌手名的标题
assertClose(
  computeTitleSimilarity('告白气球', '告白气球 - 周杰伦', ['周杰伦']),
  1.0, 0.01, '移除歌手名后相同'
)

assertClose(
  computeTitleSimilarity('告白气球 (Live)', '告白气球'),
  0.7, 0.2, '带版本标签'
)

assertClose(
  computeTitleSimilarity('七里香', '稻香'),
  0.3, 0.3, '不同歌曲'
)

console.log('✅ 标题相似度通过')

// ===== 歌手相似度测试 =====

console.log('测试歌手相似度...')

assertClose(
  computeArtistSimilarity(['周杰伦'], ['周杰伦']),
  1.0, 0.01, '歌手完全相同'
)

assertClose(
  computeArtistSimilarity(['周杰伦', '费玉清'], ['周杰伦']),
  0.5, 0.1, '部分歌手匹配'
)

assertClose(
  computeArtistSimilarity(['Taylor Swift'], ['taylor swift']),
  1.0, 0.01, '大小写不敏感'
)

console.log('✅ 歌手相似度通过')

// ===== 时长相似度测试 =====

console.log('测试时长相似度...')

assertClose(computeDurationSimilarity(240000, 240000), 1.0, 0.01, '时长相同')
assertClose(computeDurationSimilarity(240000, 243000), 1.0, 0.01, '±3 秒内')
assertClose(computeDurationSimilarity(240000, 250000), 0.9, 0.01, '±10 秒内')
assertClose(computeDurationSimilarity(240000, 290000), 0.7, 0.01, '±50 秒内')
assertClose(computeDurationSimilarity(240000, 320000), 0.3, 0.01, '>60 秒（仍保留）')

console.log('✅ 时长相似度通过')

// ===== 版本识别测试 =====

console.log('测试版本识别...')

const liveVer = extractVersion('告白气球 Live')
assert(liveVer.isLive === true, '识别 Live 版本')
assert(liveVer.isRemix === false, 'Live 版本非 Remix')

const remixVer = extractVersion('Faded (Remix)')
assert(remixVer.isRemix === true, '识别 Remix 版本')

const coverVer = extractVersion('告白气球【翻唱】')
assert(coverVer.isCover === true, '识别翻唱版本')

const pianoVer = extractVersion('告白气球 钢琴版')
assert(pianoVer.isPiano === true, '识别钢琴版')

assert(generateVersionTag(liveVer) === 'Live', '生成 Live 标签')
assert(generateVersionTag(coverVer) === '翻唱', '生成翻唱标签')
assert(generateVersionTag(pianoVer) === '钢琴版', '生成钢琴版标签')

assertClose(checkVersionConsistency('告白气球', '告白气球'), 1.0, 0.01, '无版本标签一致')
assertClose(checkVersionConsistency('告白气球 Live', '告白气球'), 0.8, 0.01, '一个有 Live 一个没有')
assertClose(checkVersionConsistency('告白气球 Live', '告白气球 Remix'), 0.6, 0.01, '不同版本但都保留')

console.log('✅ 版本识别通过')

// ===== 完整匹配测试 =====

console.log('测试完整匹配...')

const reference = {
  name: '告白气球',
  artists: [{ name: '周杰伦' }],
  durationMs: 212000,
}

const candidates = [
  {
    providerId: 'bilibili',
    sourceId: 'BV1xx411',
    title: '告白气球 - 周杰伦',
    artist: '周杰伦',
    durationMs: 212000,
  },
  {
    providerId: 'bilibili',
    sourceId: 'BV1yy411',
    title: '告白气球【钢琴版】',
    artist: '钢琴改编',
    durationMs: 180000,
  },
  {
    providerId: 'bilibili',
    sourceId: 'BV1zz411',
    title: '稻香 - 周杰伦',
    artist: '周杰伦',
    durationMs: 220000,
  }
]

const results = matchSong(reference, candidates)

assert(results.length === 3, '返回全部候选')
assert(results[0]?.candidate.sourceId === 'BV1xx411', '第一个候选分数最高')
assert((results[0]?.score ?? 0) > 0.9, '最佳匹配分数 > 0.9')

// 找到钢琴版候选
const pianoResult = results.find(r => r.candidate.sourceId === 'BV1yy411')
assert(pianoResult !== undefined, '找到钢琴版候选')
assert(pianoResult!.versionTag === '钢琴版', '钢琴版带版本标签')
assert(pianoResult!.score >= 0.5, '钢琴版保留（分数 >= 0.5）')

assert(getMatchStrategy(0.85) === 'high', '高分高置信度')
assert(getMatchStrategy(0.70) === 'medium', '中分中等置信度')
assert(getMatchStrategy(0.50) === 'low', '低分低置信度')
assert(getMatchStrategy(0.35) === 'reject', '极低分拒绝')

console.log('✅ 完整匹配通过')

// ===== 边界情况测试 =====

console.log('测试边界情况...')

assertClose(computeTitleSimilarity('', ''), 0, 0.01, '空字符串标题相似度')
assertClose(computeArtistSimilarity([], ['周杰伦']), 0, 0.01, '空歌手列表相似度')

const emptyResults = matchSong(reference, [])
assert(emptyResults.length === 0, '空候选列表')

// 测试极低质量候选（标题完全不匹配）
const lowQualityCand = [{
  providerId: 'bilibili',
  sourceId: 'BV1test',
  title: '完全无关的歌曲',
  artist: '不相关歌手',
  durationMs: 180000,
}]
const lowResults = matchSong(reference, lowQualityCand)
assert((lowResults[0]?.score ?? 1) < 0.4, '低质量候选分数 < 0.4（应被拒绝）')

console.log('✅ 边界情况通过')

// ===== 实际场景测试 =====

console.log('测试实际场景...')

// 场景 1：原唱 vs Live 版本（应该保留）
const liveRef = {
  name: '七里香',
  artists: [{ name: '周杰伦' }],
  durationMs: 300000,
}

const liveCands = [
  {
    providerId: 'bilibili',
    sourceId: 'BV1aa',
    title: '七里香 (Live)',
    artist: '周杰伦',
    durationMs: 320000,
  }
]

const liveMatch = matchSong(liveRef, liveCands)
assert((liveMatch[0]?.score ?? 0) >= 0.6, 'Live 版本保留（分数 >= 0.6）')
assert(liveMatch[0]?.versionTag === 'Live', 'Live 版本带标签')

// 场景 2：长标题匹配
const longRef = {
  name: '可惜没如果',
  artists: [{ name: 'JJ林俊杰' }],
  durationMs: 270000,
}

const longCands = [
  {
    providerId: 'bilibili',
    sourceId: 'BV1bb',
    title: '【HD】JJ林俊杰 - 可惜没如果【官方MV】',
    artist: 'JJ林俊杰',
    durationMs: 270000,
  }
]

const longMatch = matchSong(longRef, longCands)
// 由于标题包含大量装饰词，分数会较低，但歌手+时长完全匹配，整体仍可接受
assert((longMatch[0]?.score ?? 0) > 0.70, '长标题匹配（官方MV加分，分数 > 0.70）')

// 场景 3：翻唱版（应该保留）
const coverRef = {
  name: '告白气球',
  artists: [{ name: '周杰伦' }],
  durationMs: 212000,
}

const coverCands = [
  {
    providerId: 'bilibili',
    sourceId: 'BV1cc',
    title: '告白气球【翻唱】',
    artist: '某UP主',
    durationMs: 220000,
  }
]

const coverMatch = matchSong(coverRef, coverCands)
assert((coverMatch[0]?.score ?? 0) >= 0.5, '翻唱版保留（分数 >= 0.5）')
assert(coverMatch[0]?.versionTag === '翻唱', '翻唱版带标签')

console.log('✅ 实际场景通过')

console.log('\n🎉 所有测试通过！')
console.log('\n匹配策略摘要：')
console.log('- 高置信度（≥0.80）：自动匹配或首选')
console.log('- 中等置信度（0.60-0.79）：显示为候选')
console.log('- 低置信度（0.40-0.59）：需用户确认')
console.log('- 拒绝（<0.40）：不显示')
console.log('\n版本标签：Live / Remix / 翻唱 / 钢琴版 / 吉他版 / 伴奏 / 加速 / 减速 / 原声')
