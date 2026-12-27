/**
 * 前端 ↔ Rust 本地曲库同步命令的薄封装。
 * 非 Tauri 环境（浏览器开发预览）或相应命令不可用时静默返回 null，不影响阶段 1 的偏好同步。
 */
import { invoke } from '@tauri-apps/api/core'
import { isTauriRuntime } from '../utils/runtime.ts'

export interface ZtLocalSyncSummary {
  pushed: number
  pulled: number
  pending: number
  lastSyncAt: number
}

export interface ZtLocalSyncStatus {
  configured: boolean
  pending: number
  lastSyncAt: number
}

export interface ZtLocalSyncRunResult {
  supported: boolean
  summary?: ZtLocalSyncSummary
  error?: string
}

export async function ztLocalSyncSetSession(token: string, userId: string, email?: string, base?: string): Promise<boolean | null> {
  if (!isTauriRuntime()) return null
  try {
    return await invoke<boolean>('sync_set_session', { token, userId, ...(email ? { email } : {}), ...(base ? { base } : {}) })
  } catch {
    return null
  }
}

/** 用 ZT 的邮箱+口令在本地 SQLite 侧建立/校验对应账号，供本地曲库同步使用。 */
export async function ztLocalEnsureAccount(email: string, password: string, displayName = ''): Promise<boolean> {
  if (!isTauriRuntime()) return false
  try {
    await invoke('account_login', { email, password })
    return true
  } catch {}
  try {
    await invoke('account_create', { email, password, displayName: displayName || email.split('@')[0] })
    return true
  } catch {
    return false
  }
}

export async function ztLocalSyncClearSession(): Promise<void> {
  if (!isTauriRuntime()) return
  try {
    await invoke('sync_set_session', { token: null, userId: null })
  } catch {}
}

export async function ztLocalSyncRun(): Promise<ZtLocalSyncRunResult> {
  if (!isTauriRuntime()) return { supported: false }
  try {
    const result = await invoke<Partial<ZtLocalSyncSummary>>('sync_now')
    return {
      supported: true,
      summary: {
        pushed: Number(result?.pushed) || 0,
        pulled: Number(result?.pulled) || 0,
        pending: Number(result?.pending) || 0,
        lastSyncAt: Number(result?.lastSyncAt) || 0,
      },
    }
  } catch (cause) {
    const message = typeof cause === 'string' ? cause : cause instanceof Error ? cause.message : '本地曲库同步失败'
    if (/no active local account/i.test(message)) return { supported: false }
    return { supported: true, error: message }
  }
}

export async function ztLocalSyncStatus(): Promise<ZtLocalSyncStatus | null> {
  if (!isTauriRuntime()) return null
  try {
    const result = await invoke<Partial<ZtLocalSyncStatus>>('sync_status')
    return {
      configured: result?.configured === true,
      pending: Number(result?.pending) || 0,
      lastSyncAt: Number(result?.lastSyncAt) || 0,
    }
  } catch {
    return null
  }
}
