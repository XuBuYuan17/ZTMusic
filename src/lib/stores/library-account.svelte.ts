import { auth } from './auth.svelte.ts'
import { apiSession } from '../api/session.ts'
import { readPageSnapshot } from '../utils/storage.ts'
import { summarizeLibraryAccount, type LibraryAccountSource, type LibraryAccountSummary } from '../services/library-account.ts'

let current = $state<LibraryAccountSummary | null>(null)

function cached(userId: string): LibraryAccountSummary | null {
  const scope = JSON.stringify([apiSession.getBase(), userId])
  const snapshot = readPageSnapshot<{ library?: LibraryAccountSource }>('startup-library-v1', scope)
  const library = snapshot?.library
  if (!library?.profile || !library.stats || !Array.isArray(library.createdPlaylists) || !Array.isArray(library.savedPlaylists)) return null
  return summarizeLibraryAccount(userId, library, {
    nickname: auth.user?.nickname,
    avatarUrl: auth.user?.avatarUrl,
  })
}

export const libraryAccount = {
  publish(summary: LibraryAccountSummary): void { current = summary },
  get forCurrentUser(): LibraryAccountSummary | null {
    const user = auth.user
    if (!auth.isLoggedIn || user?.userId == null) return null
    const userId = String(user.userId)
    if (current?.userId === userId) return current
    return cached(userId) ?? summarizeLibraryAccount(userId, null, {
      nickname: user.nickname,
      avatarUrl: user.avatarUrl,
    })
  },
}
