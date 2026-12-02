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
