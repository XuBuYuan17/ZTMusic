import { getStorageJson, removeStorage, setStorage } from '../utils/storage.ts'
import { ztLogin, ztRegister, type ZtAccountSession } from '../services/zt-account.ts'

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
  async login(email: string, password: string): Promise<void> {
    save(await ztLogin(email, password))
  },
  async register(email: string, password: string, inviteCode: string): Promise<void> {
    save(await ztRegister(email, password, inviteCode))
  },
  logout(): void {
    session = null
    removeStorage(STORAGE_KEY)
  },
}
