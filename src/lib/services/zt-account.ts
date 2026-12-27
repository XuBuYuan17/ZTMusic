// ZT 账户：HK PocketBase（sync.xubuyuan.top）的 users 集合。
// 注册需要邀请码，登录用邮箱 + 密码；这里只负责请求与错误文案归一。

export const ZT_ACCOUNT_BASE = 'https://sync.xubuyuan.top'

export interface ZtAccountUser {
  id: string
  email: string
  name: string
  syncEnabled: boolean
}

export interface ZtAccountSession {
  token: string
  user: ZtAccountUser
}

interface PbFieldError { code?: string; message?: string }
interface PbErrorBody { status?: number; message?: string; data?: Record<string, PbFieldError | string> }

const FIELD_ERROR_TEXT: Record<string, string> = {
  validation_invalid_credentials: '邮箱或密码不正确',
  validation_not_unique: '该邮箱已注册',
  validation_invalid_email: '邮箱格式不正确',
  validation_min_text_constraint: '密码至少 8 位',
  validation_required: '请填写必填项',
}

const MESSAGE_TEXT: Record<string, string> = {
  'Failed to authenticate.': '邮箱或密码不正确',
  'Too many requests.': '操作过于频繁，请稍后再试',
  "The requested resource wasn't found.": 'ZT 账户服务不存在该接口',
}

function pickError(body: unknown, status: number): Error {
  const pb = body && typeof body === 'object' ? body as PbErrorBody : null
  const fields = pb?.data && typeof pb.data === 'object' ? Object.values(pb.data) : []
  for (const field of fields) {
    if (!field || typeof field !== 'object') continue
    if (field.code && FIELD_ERROR_TEXT[field.code]) return new Error(FIELD_ERROR_TEXT[field.code])
    if (typeof field.message === 'string' && field.message) return new Error(field.message.replace(/\.$/, ''))
  }
  const message = typeof pb?.message === 'string' ? pb.message : ''
  if (message) {
    if (MESSAGE_TEXT[message]) return new Error(MESSAGE_TEXT[message])
    if (/[\u4e00-\u9fff]/.test(message)) return new Error(message.replace(/\.$/, ''))
  }
  return new Error(`ZT 账户请求失败（${status}）`)
}

export interface ZtRequestOptions {
  method?: string
  token?: string
  body?: unknown
  query?: string
}

export async function ztApiRequest<T>(path: string, options: ZtRequestOptions = {}): Promise<T> {
  const { method = 'POST', token, body, query } = options
  const headers: Record<string, string> = {}
  if (body !== undefined) headers['Content-Type'] = 'application/json'
  if (token) headers.Authorization = token
  let response: Response
  try {
    response = await fetch(`${ZT_ACCOUNT_BASE}${path}${query ? `?${query}` : ''}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    })
  } catch {
    throw new Error('无法连接 ZT 账户服务，请检查网络')
  }
  if (response.status === 204) return undefined as T
  const payload = await response.json().catch(() => null) as unknown
  if (!response.ok) {
    if (response.status === 401 || response.status === 403) throw new Error('ZT 账户登录已失效，请重新登录')
    throw pickError(payload, response.status)
  }
  if (payload === null || typeof payload !== 'object') throw new Error('ZT 账户服务返回异常')
  return payload as T
}

function toUser(record: Record<string, unknown>): ZtAccountUser {
  return {
    id: typeof record.id === 'string' ? record.id : '',
    email: typeof record.email === 'string' ? record.email : '',
    name: typeof record.name === 'string' ? record.name : '',
    syncEnabled: record.syncEnabled === true,
  }
}

function toSession(body: { token?: unknown; record?: unknown }): ZtAccountSession {
  const record = body.record && typeof body.record === 'object' ? body.record as Record<string, unknown> : {}
  return {
    token: typeof body.token === 'string' ? body.token : '',
    user: toUser(record),
  }
}

export async function ztLogin(email: string, password: string): Promise<ZtAccountSession> {
  const body = await ztApiRequest<{ token?: unknown; record?: unknown }>('/api/collections/users/auth-with-password', { body: { identity: email, password } })
  const session = toSession(body)
  if (!session.token) throw new Error('ZT 账户登录失败：未返回会话')
  return session
}

export async function ztRegister(email: string, password: string, inviteCode: string): Promise<ZtAccountSession> {
  await ztApiRequest('/api/collections/users/records', { body: { email, password, passwordConfirm: password, inviteCode, syncEnabled: true } })
  return ztLogin(email, password)
}

export async function ztSetSyncEnabled(token: string, userId: string, enabled: boolean): Promise<ZtAccountUser> {
  const record = await ztApiRequest<Record<string, unknown>>(`/api/collections/users/records/${encodeURIComponent(userId)}`, {
    method: 'PATCH',
    token,
    body: { syncEnabled: enabled },
  })
  return toUser(record)
}
