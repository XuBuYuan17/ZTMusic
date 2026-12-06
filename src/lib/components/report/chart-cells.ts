/**
 * 聆听图表的格子模型：热力图 / 日历 / 条形图都吃同一份 WallCell。
 */
export interface WallCell {
  key: string
  /** 格子里显示的短标签（日期的「日」、小时数、星期几） */
  label: string
  /** title 里的完整说明 */
  caption: string
  value: number
  /** 0 = 没听，1–5 按整段区间的最大值五等分 */
  level: number
}

/** 0 级是「没听」，任何非零值至少 1 级 */
export function levelOf(value: number, max: number): number {
  return value > 0 ? Math.min(5, Math.ceil(value / max * 5)) : 0
}

export function cellsFromChart(chart: { day: string; milliseconds: number }[], max: number): WallCell[] {
  return chart.map(day => ({
    key: day.day,
    label: day.day.slice(8),
    caption: day.day,
    value: day.milliseconds,
    level: levelOf(day.milliseconds, max),
  }))
}

/** 列是一周，前面补上这段区间开始时还没到的几天，格子才对得上星期 */
export function slotsOf(cells: WallCell[]) {
  const lead = cells.length ? (new Date(`${cells[0]!.key}T12:00:00`).getDay() + 6) % 7 : 0
  const slots: (WallCell | null)[] = [...new Array<null>(lead).fill(null), ...cells]
  return { slots, lead, cols: Math.ceil(slots.length / 7) }
}

/** 一周可能横跨两个月，取这周第一天所在的月份，和 GitHub 一个算法 */
export function monthMarksOf(slots: (WallCell | null)[], cols: number) {
  const marks: { key: string; label: string; start: number; span: number }[] = []
  for (let col = 0; col < cols; col++) {
    const cell = slots.slice(col * 7, col * 7 + 7).find(Boolean)
    if (!cell) continue
    const month = cell.key.slice(0, 7)
    const last = marks.at(-1)
    if (last?.key === month) last.span++
    else marks.push({ key: month, label: `${Number(month.slice(5))} 月`, start: col, span: 1 })
  }
  return marks
}
