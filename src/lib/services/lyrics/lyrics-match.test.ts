import assert from 'node:assert/strict'
import {
  cleanTitle, diceSimilarity, detectVersions, artistsFromDesc, extractBilibiliMeta,
  scoreCandidate, judgeConfidence, normalizeText, parseImportedLyrics, lyricSourcePolicy, MATCH_HIGH,
} from './lyrics-match.ts'

let passed = 0
const check = (name: string, fn: () => void) => {
  try { fn(); passed++ }
  catch (error) { console.error(`FAIL ${name}:`, error instanceof Error ? error.message : error) ; process.exitCode = 1 }
}

check('cleanTitle 优先取书名号', () => {
  assert.equal(cleanTitle('发现《晴天》'), '晴天')
})

check('cleanTitle 去掉宣传噪声但保留歌名', () => {
  assert.equal(cleanTitle('【4K】周杰伦 - 晴天 官方MV 高音质'), '周杰伦 - 晴天')
})

check('cleanTitle 剥序号前缀', () => {
  assert.equal(cleanTitle('01. 夜曲'), '夜曲')
})

check('版本词保留而不是当噪声删掉', () => {
  assert.deepEqual(detectVersions('晴天 Live 版'), ['live'])
  assert.deepEqual(detectVersions('晴天 现场版'), ['live'])
  assert.deepEqual(detectVersions('晴天 (Instrumental)'), ['instrumental'])
  assert.deepEqual(detectVersions('晴天 翻唱'), ['cover'])
  assert.deepEqual(detectVersions('晴天'), [])
})

check('normalizeText 抹平大小写与标点', () => {
  assert.equal(normalizeText('Hello, World!'), 'hello world')
  assert.equal(normalizeText('ＡＢＣ　１２３'), 'abc 123')
})

check('diceSimilarity 相同为 1、无关为 0', () => {
  assert.equal(diceSimilarity('晴天', '晴天'), 1)
  assert.equal(diceSimilarity('晴天', '七里香'), 0)
  assert.ok(diceSimilarity('晴天', '晴天 live') > 0.2)
})

check('简介里取歌手，作词作曲不当歌手', () => {
  assert.deepEqual(artistsFromDesc('原唱：周杰伦\n作词：方文山\n作曲：周杰伦'), ['周杰伦'])
})

check('多 P 视频用分 P 标题且标记为合集', () => {
  const meta = extractBilibiliMeta({ title: '某合集', part: '第三首 夜曲', pages: 5, duration: 240, bgm: '不该用这个' })
  assert.equal(meta.title, '夜曲')
  assert.equal(meta.collection, true)
})

check('单 P 优先 BGM 标签', () => {
  const meta = extractBilibiliMeta({ title: '【搬运】某视频', bgm: '晴天', pages: 1, duration: 269 })
  assert.equal(meta.title, '晴天')
  assert.equal(meta.collection, false)
})

check('纯音乐视频判为 instrumental', () => {
  const meta = extractBilibiliMeta({ title: '晴天 纯音乐', pages: 1, duration: 269 })
  assert.equal(meta.instrumental, true)
})

const target = { title: '晴天', artists: ['周杰伦'], duration: 269, versions: [] as string[], instrumental: false }

check('同名同歌手同长度 → 高置信', () => {
  const { score, rejected } = scoreCandidate(target, { title: '晴天', artists: ['周杰伦'], duration: 268 })
  assert.equal(rejected, false)
  assert.ok(score >= MATCH_HIGH, `score=${score}`)
  assert.equal(judgeConfidence(score), 'high')
})

check('只有歌名对、长度差太多 → 不能自动采用', () => {
  const { score } = scoreCandidate(target, { title: '晴天', artists: [], duration: 420 })
  assert.ok(score < MATCH_HIGH, `score=${score}`)
})

check('只有歌名、没有歌手和时长 → 不能自动采用', () => {
  const { score } = scoreCandidate(target, { title: '晴天', artists: [], duration: 0 })
  assert.ok(score < MATCH_HIGH, `score=${score}`)
})

check('伴奏版不能顶替人声版', () => {
  const { rejected } = scoreCandidate(target, { title: '晴天 (Instrumental)', artists: ['周杰伦'], duration: 269 })
  assert.equal(rejected, true)
})

check('Live 版冲突要压分', () => {
  const live = { ...target, versions: ['live'] }
  const studio = scoreCandidate(target, { title: '晴天', artists: ['周杰伦'], duration: 269 }).score
  const cross = scoreCandidate(live, { title: '晴天', artists: ['周杰伦'], duration: 269 }).score
  assert.ok(cross < studio, `cross=${cross} studio=${studio}`)
})

check('翻唱目标匹配到原版要压分', () => {
  const cover = { ...target, versions: ['cover'] }
  const { score } = scoreCandidate(cover, { title: '晴天', artists: ['周杰伦'], duration: 269 })
  assert.ok(score < MATCH_HIGH, `score=${score}`)
})

check('歌名不对时缺歌手字段不能算满分', () => {
  const { score } = scoreCandidate(target, { title: '七里香', artists: [], duration: 269 })
  assert.ok(score < 0.55, `score=${score}`)
})

check('标题只多几个字不能靠包含关系拿高置信', () => {
  const meta = extractBilibiliMeta({ title: '不存在的视频', pages: 1, duration: 100 })
  const { score } = scoreCandidate(
    { title: meta.title, artists: meta.artists, duration: meta.duration, versions: meta.versions, album: '', instrumental: false },
    { title: '不存在的', artists: ['陈亦洺'], duration: 100 },
  )
  assert.ok(score < MATCH_HIGH, `score=${score}`)
})

check('不知道歌手时，歌名完全一致仍可高置信', () => {
  const { score } = scoreCandidate(target, { title: '晴天', artists: [], duration: 269 })
  assert.ok(score >= MATCH_HIGH, `score=${score}`)
})

check('标题里带歌手名时去掉歌手段', () => {
  const meta = extractBilibiliMeta({ title: '周杰伦 - 晴天', desc: '原唱：周杰伦', pages: 1, duration: 269 })
  assert.equal(meta.title, '晴天')
  assert.deepEqual(meta.artists, ['周杰伦'])
})

check('置信度分档', () => {
  assert.equal(judgeConfidence(0.9, 0.5), 'high')
  assert.equal(judgeConfidence(0.9, 0.85), 'medium')
  assert.equal(judgeConfidence(0.6), 'medium')
  assert.equal(judgeConfidence(0.3), 'low')
})

check('翻唱优先同视频字幕，原曲搬运不用 AI 字幕', () => {
  const cover = extractBilibiliMeta({ title: '【填词】素颜', bgm: '素颜', pages: 1, duration: 213 })
  assert.equal(lyricSourcePolicy(cover).ownVersionFirst, true)
  assert.equal(lyricSourcePolicy(cover).allowAiSubtitle, true)

  const original = extractBilibiliMeta({ title: '素颜 MV', bgm: '素颜', pages: 1, duration: 238 })
  assert.equal(lyricSourcePolicy(original).ownVersionFirst, false)
  assert.equal(lyricSourcePolicy(original).allowAiSubtitle, false)

  const multiPart = extractBilibiliMeta({ title: '翻唱合集', part: '第一首', bgm: '', pages: 6, duration: 200 })
  assert.equal(lyricSourcePolicy(multiPart).allowAiSubtitle, true)

  const playlist = extractBilibiliMeta({ title: '循环歌单 | 素颜', bgm: '素颜', pages: 1, duration: 2625 })
  assert.equal(lyricSourcePolicy(playlist).humanSubtitleOnly, true)
})

check('导入 LRC 用真实时间轴', () => {
  const lines = parseImportedLyrics('[00:01.00]第一句\n[00:03.50]第二句')
  assert.deepEqual(lines.map(line => [line.time, line.text]), [[1, '第一句'], [3.5, '第二句']])
})

check('导入无时间轴 TXT 也能出可渲染的行', () => {
  const lines = parseImportedLyrics('甲\n乙\n\n丙')
  assert.equal(lines.length, 3)
  assert.deepEqual(lines.map(line => line.text), ['甲', '乙', '丙'])
  assert.ok(lines.every(line => typeof line.time === 'number'))
})

console.log(`lyrics-match: ${passed} passed, ${process.exitCode ? 'some failed' : 0} failed`)
