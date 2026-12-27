import { getStorageJson, removeStorage, setStorage } from '../utils/storage.ts'
import { ztLogin, ztRegister, ztSetSyncEnabled, type ZtAccountSession, type ZtAccountUser } from '../services/zt-account.ts'

const STORAGE_KEY = 'zt_account_session'

function restore(): ZtAccountSession | null {
  const saved = getStorageJson<ZtAccountSession | null>(STORAGE_KEY, null)
  return saved?.token && saved.user?.email ? saved : null
}

let session = $state<ZtAccountSession | null>(restore())

function save(next: ZtAccountSession): void {
  session = next
  setStorage(STORAGE_KEY, next)
}

export const ztAccount = {
  get isLoggedIn(): boolean { return Boolean(session?.token) },
  get email(): string { return session?.user.email ?? '' },
  get token(): string { return session?.token ?? '' },
  get userId(): string { return session?.user.id ?? '' },
  get name(): string { return session?.user.name ?? '' },
  get syncEnabled(): boolean { return session?.user.syncEnabled === true },
  get user(): ZtAccountUser | null { return session?.user ?? null },
  async login(email: string, password: string): Promise<void> {
    save(await ztLogin(email, password))
  },
  async register(email: string, password: string, inviteCode: string): Promise<void> {
    save(await ztRegister(email, password, inviteCode))
  },
  async setSyncEnabled(enabled: boolean): Promise<void> {
    if (!session?.token || !session.user.id) throw new Error('请先登录 ZT 账户')
    const user = await ztSetSyncEnabled(session.token, session.user.id, enabled)
    save({ token: session.token, user: { ...user, id: user.id || session.user.id, email: user.email || session.user.email } })
  },
  logout(): void {
    session = null
    removeStorage(STORAGE_KEY)
  },
}
