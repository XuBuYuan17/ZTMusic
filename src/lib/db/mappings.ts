/**
 * 音源映射缓存
 *
 * 存储跨平台歌曲音源映射关系，避免重复匹配。
 *
 * 表结构：
 *   - ncm_id: 网易云歌曲 ID（主键）
 *   - provider_id: 音源提供商（如 'bilibili'）
 *   - source_id: 外部平台的音源 ID（如 BV 号）
 *   - match_score: 匹配分数（0-1）
 *   - match_method: 匹配方法（'auto' | 'manual'）
 *   - matched_at: 匹配时间戳
 *   - metadata: JSON 格式的元数据（标题、歌手、时长、版本标签）
 */

import { ensureDB, getDB } from './init.ts'
import { debugLog, swallowError } from '../utils/logging.ts'
import type { SongId } from '../types/music.ts'

export interface SourceMapping {
  ncmId: number
  providerId: string
  sourceId: string
  matchScore: number
  matchMethod: 'auto' | 'manual'
  matchedAt: number
  metadata: {
    title: string
    artist: string
    durationMs: number
    versionTag?: string
  }
}

export interface SourceMappingInput {
  providerId: string
  sourceId: string
  matchScore: number
  matchMethod: 'auto' | 'manual'
  metadata: {
    title: string
    artist: string
    durationMs: number
    versionTag?: string
  }
}

/**
 * 初始化 source_mappings 表
 * 由 init.ts 调用
 */
export async function initSourceMappingsTable(): Promise<void> {
  const db = getDB()
  if (!db) return

  try {
    // 创建表
    await db.sql(`
      CREATE TABLE IF NOT EXISTS source_mappings (
        ncm_id INTEGER NOT NULL,
        provider_id TEXT NOT NULL,
        source_id TEXT NOT NULL,
        match_score REAL NOT NULL,
        match_method TEXT NOT NULL,
        matched_at INTEGER NOT NULL,
        metadata TEXT NOT NULL,
        PRIMARY KEY (ncm_id, provider_id)
      )
    `)

    // 创建索引
    await db.sql(`
      CREATE INDEX IF NOT EXISTS idx_source_mappings_provider
      ON source_mappings(provider_id, source_id)
    `)

    debugLog('db', 'source_mappings table initialized')
  } catch (error) {
    debugLog('db', 'failed to init source_mappings', { error })
    throw error
  }
}

/**
 * 保存音源映射
 */
export async function saveSourceMapping(
  ncmId: SongId,
  mapping: SourceMappingInput
): Promise<void> {
  if (typeof ncmId !== 'number' || ncmId <= 0) {
    throw new Error(`Invalid ncmId: ${ncmId}`)
  }

  const available = await ensureDB()
  if (!available) {
    debugLog('db', 'saveSourceMapping: database not available')
    return
  }

  const db = getDB()
  if (!db) return

  try {
    const metadataJson = JSON.stringify(mapping.metadata)

    await db.sql(
      `INSERT OR REPLACE INTO source_mappings
       (ncm_id, provider_id, source_id, match_score, match_method, matched_at, metadata)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
      ncmId,
      mapping.providerId,
      mapping.sourceId,
      mapping.matchScore,
      mapping.matchMethod,
      Date.now(),
      metadataJson
    )

    debugLog('db', 'source mapping saved', {
      ncmId,
      providerId: mapping.providerId,
      sourceId: mapping.sourceId,
    })
  } catch (error) {
    debugLog('db', 'failed to save source mapping', { error, ncmId })
    throw error
  }
}

/**
 * 获取指定歌曲的所有音源映射
 * 按匹配分数降序排序
 */
export async function getSourceMappings(ncmId: SongId): Promise<SourceMapping[]> {
  if (typeof ncmId !== 'number' || ncmId <= 0) {
    return []
  }

  const available = await ensureDB()
  if (!available) return []

  const db = getDB()
  if (!db) return []

  try {
    const rows = await db.sql(
      `SELECT ncm_id, provider_id, source_id, match_score, match_method, matched_at, metadata
       FROM source_mappings
       WHERE ncm_id = ?
       ORDER BY match_score DESC`,
      ncmId
    )

    return rows.map(row => ({
      ncmId: Number(row.ncm_id),
      providerId: String(row.provider_id),
      sourceId: String(row.source_id),
      matchScore: Number(row.match_score),
      matchMethod: String(row.match_method) as 'auto' | 'manual',
      matchedAt: Number(row.matched_at),
      metadata: JSON.parse(String(row.metadata)),
    }))
  } catch (error) {
    debugLog('db', 'failed to get source mappings', { error, ncmId })
    return []
  }
}

/**
 * 获取指定 Provider 的映射
 */
export async function getSourceMappingByProvider(
  ncmId: SongId,
  providerId: string
): Promise<SourceMapping | null> {
  if (typeof ncmId !== 'number' || ncmId <= 0) {
    return null
  }

  const available = await ensureDB()
  if (!available) return null

  const db = getDB()
  if (!db) return null

  try {
    const rows = await db.sql(
      `SELECT ncm_id, provider_id, source_id, match_score, match_method, matched_at, metadata
       FROM source_mappings
       WHERE ncm_id = ? AND provider_id = ?`,
      ncmId,
      providerId
    )

    if (rows.length === 0) return null

    const row = rows[0]
    if (!row) return null

    return {
      ncmId: Number(row.ncm_id),
      providerId: String(row.provider_id),
      sourceId: String(row.source_id),
      matchScore: Number(row.match_score),
      matchMethod: String(row.match_method) as 'auto' | 'manual',
      matchedAt: Number(row.matched_at),
      metadata: JSON.parse(String(row.metadata)),
    }
  } catch (error) {
    debugLog('db', 'failed to get source mapping by provider', { error, ncmId, providerId })
    return null
  }
}

/**
 * 删除指定映射
 */
export async function deleteSourceMapping(
  ncmId: SongId,
  providerId: string
): Promise<void> {
  if (typeof ncmId !== 'number' || ncmId <= 0) {
    return
  }

  const available = await ensureDB()
  if (!available) return

  const db = getDB()
  if (!db) return

  try {
    await db.sql(
      `DELETE FROM source_mappings WHERE ncm_id = ? AND provider_id = ?`,
      ncmId,
      providerId
    )

    debugLog('db', 'source mapping deleted', { ncmId, providerId })
  } catch (error) {
    debugLog('db', 'failed to delete source mapping', { error, ncmId, providerId })
  }
}

/**
 * 清除所有音源映射（用于重置）
 */
export async function clearAllSourceMappings(): Promise<number> {
  const available = await ensureDB()
  if (!available) return 0

  const db = getDB()
  if (!db) return 0

  try {
    // 先统计数量
    const countRows = await db.sql(`SELECT COUNT(*) as count FROM source_mappings`)
    const count = Number(countRows[0]?.count || 0)

    // 删除
    await db.sql(`DELETE FROM source_mappings`)

    debugLog('db', 'all source mappings cleared', { count })
    return count
  } catch (error) {
    debugLog('db', 'failed to clear source mappings', { error })
    return 0
  }
}

/**
 * 获取映射统计信息
 */
export async function getSourceMappingsStats(): Promise<{
  total: number
  byProvider: Record<string, number>
  autoMatched: number
  manualMatched: number
}> {
  const available = await ensureDB()
  if (!available) {
    return { total: 0, byProvider: {}, autoMatched: 0, manualMatched: 0 }
  }

  const db = getDB()
  if (!db) {
    return { total: 0, byProvider: {}, autoMatched: 0, manualMatched: 0 }
  }

  try {
    // 总数
    const totalRows = await db.sql(`SELECT COUNT(*) as count FROM source_mappings`)
    const total = Number(totalRows[0]?.count || 0)

    // 按 Provider 统计
    const providerRows = await db.sql(
      `SELECT provider_id, COUNT(*) as count
       FROM source_mappings
       GROUP BY provider_id`
    )
    const byProvider: Record<string, number> = {}
    for (const row of providerRows) {
      byProvider[String(row.provider_id)] = Number(row.count)
    }

    // 按匹配方法统计
    const methodRows = await db.sql(
      `SELECT match_method, COUNT(*) as count
       FROM source_mappings
       GROUP BY match_method`
    )
    let autoMatched = 0
    let manualMatched = 0
    for (const row of methodRows) {
      const count = Number(row.count)
      if (row.match_method === 'auto') autoMatched = count
      if (row.match_method === 'manual') manualMatched = count
    }

    return { total, byProvider, autoMatched, manualMatched }
  } catch (error) {
    debugLog('db', 'failed to get source mappings stats', { error })
    return { total: 0, byProvider: {}, autoMatched: 0, manualMatched: 0 }
  }
}
