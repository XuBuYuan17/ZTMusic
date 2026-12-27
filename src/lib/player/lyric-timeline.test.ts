/**
 * Line-level lyric timeline self-check.
 * Run: node --experimental-strip-types src/lib/player/lyric-timeline.test.ts
 */
import { buildLyricNodes, findActiveNodeIndex, intervalState, intervalTargetExpanded, isMetadataLine } from './lyric-timeline.ts'
import type { DisplayLyricLine } from '../services/lyrics/lyrics-types.ts'

let passed = 0
let failed = 0
function assert(condition: unknown, message: string) {
  if (condition) passed++
  else { console.error('FAIL:', message); failed++ }
}
function eq(actual: unknown, expected: unknown, message: string) {
  if (actual === expected) passed++
  else { console.error(`FAIL: ${message} — expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`); failed++ }
}
function line(time: number, text: string, translation = ''): DisplayLyricLine {
  return { time, text, translation }
}

assert(isMetadataLine('作词 : 某人'), 'Chinese metadata line detected')
assert(isMetadataLine('Producer：Someone'), 'English metadata line detected')
assert(!isMetadataLine('作曲家的夜晚'), 'normal lyric starting with metadata word is kept')

{
  const nodes = buildLyricNodes([line(0, '作词 : 某人'), line(7.5, '第一句'), line(12, '第二句')])
  eq(nodes.length, 3, 'metadata filtered and intro interval inserted')
  eq(nodes[0]!.kind, 'interval', 'intro interval comes first')
  eq(nodes[0]!.start, 4.3, 'intro countdown only starts 3.2s before first lyric')
  eq(nodes[0]!.end, 7.5, 'intro ends at first lyric')
  eq(nodes[1]!.text, '第一句', 'first real line')
  eq(nodes[1]!.focusStart, 6.9, 'first lyric gets 600ms look-ahead focus')
  eq(intervalTargetExpanded(nodes[0]!, 6.89), true, 'intro is expanded before retract')
  eq(intervalTargetExpanded(nodes[0]!, 6.9), false, 'intro starts collapsing 600ms before next line')
}

{
  const nodes = buildLyricNodes([line(1, 'A'), line(9, 'B')])
  eq(nodes.map(n => n.kind).join(','), 'line,interval,line', 'long gap interval inserted')
  eq(nodes[1]!.start, 5.8, 'gap countdown only starts 3.2s before next line')
  eq(nodes[1]!.end, 9, 'gap interval ends at next line')
  eq(nodes[2]!.focusStart, 8.4, 'next line focuses 600ms before singing')
  eq(findActiveNodeIndex(nodes, 1), 0, 'line active at start')
  eq(findActiveNodeIndex(nodes, 5.7), 0, 'line stays active before the countdown window')
  eq(findActiveNodeIndex(nodes, 6), 1, 'interval active in countdown window')
  eq(findActiveNodeIndex(nodes, 8.5), 2, 'next line takes focus during retract')
  eq(findActiveNodeIndex(nodes, 10), 2, 'last line remains active')
  eq(findActiveNodeIndex([], 1), -1, 'empty timeline returns -1')
}

{
  const nodes = buildLyricNodes([line(2, 'A'), line(5.5, 'B'), line(8, 'C')])
  eq(nodes.every(n => n.kind === 'line'), true, 'short gap does not create intervals')
  eq(buildLyricNodes([line(1.5, 'A'), line(8, 'B')]).every(n => n.kind === 'line'), true, 'gap just below 7s stays quiet')
  eq(buildLyricNodes([line(6, 'A')])[0]!.kind, 'interval', 'intro threshold is inclusive')
  eq(buildLyricNodes([line(5.99, 'A')])[0]!.kind, 'line', 'intro below threshold is not inserted')
}

{
  const nodes = buildLyricNodes([line(1, 'A', '甲'), line(9, 'B', '乙')])
  const interval = nodes[1]!
  const before = intervalState(interval, 5.7)
  eq(before.presence, 0, 'interval hidden before countdown window')
  eq(intervalTargetExpanded(interval, 5.79), false, 'interval row stays collapsed before countdown')
  eq(intervalTargetExpanded(interval, 6), true, 'interval row expands only for the final countdown')
  const middle = intervalState(interval, 7)
  eq(middle.presence, 1, 'interval fully visible during countdown')
  assert(middle.progress > 0.4 && middle.progress < 0.6, 'interval progress is time-based')
  const retracting = intervalState(interval, 8.7)
  assert(retracting.presence > 0.4 && retracting.presence < 0.6, 'interval retracts over last 600ms')
  eq(intervalState(interval, 9).presence, 0, 'interval fully retracted at end')
  eq(intervalState(interval, Number.NaN).presence, 0, 'non-finite time does not break interval state')
  eq(nodes[2]!.translation, '乙', 'translation stays attached to line')
}


console.log(`\nlyric-timeline: ${passed} passed, ${failed} failed`)
if (failed) process.exitCode = 1
