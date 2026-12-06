import { getStorageJson, setStorage } from '../utils/storage.ts'

const key = 'bilibili_hidden_folders'
export const BILI_FOLDERS_CHANGE = 'bilibili-folders-change'

export function hiddenBiliFolders(): number[] {
  const value = getStorageJson<unknown>(key, [])
  return Array.isArray(value) ? value.filter((id): id is number => Number.isSafeInteger(id) && id > 0) : []
}

export function setBiliFolderVisible(id: number, visible: boolean): void {
  if (!Number.isSafeInteger(id) || id <= 0) return
  const hidden = new Set(hiddenBiliFolders())
  if (visible) hidden.delete(id)
  else hidden.add(id)
  setStorage(key, [...hidden])
  if (typeof window !== 'undefined') window.dispatchEvent(new Event(BILI_FOLDERS_CHANGE))
}
