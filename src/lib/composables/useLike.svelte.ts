import { untrack } from 'svelte'
import { SvelteMap } from 'svelte/reactivity'
import type { SongId } from '../types/music.ts'
import { player } from '../stores/player.svelte.ts'
import { auth } from '../stores/auth.svelte.ts'
import { ncm } from '../api/client.ts'
import { readLikeCheck } from '../utils/like-check.ts'
import { notifyLikeChange } from '../services/likes.ts'
import { BILI_LIBRARY_CHANGE, loadBiliMembership } from '../player/bilibili-library.ts'

interface LikeState { liked: boolean; busy: boolean; known: boolean; mutating?: boolean }
const empty: LikeState = { liked: false, busy: false, known: false }
const states = new SvelteMap<string, LikeState>()
function uid(): SongId | null {
  const value = auth.user?.userId || auth.user?.id
  return auth.isLoggedIn && (typeof value === 'number' || typeof value === 'string') ? value : null
}
const keyFor = (owner: SongId, id: SongId) => JSON.stringify([String(owner), String(id)])
function put(key: string, state: LikeState) {
  states.set(key, state)
  if (states.size > 512) {
    for (const [old, value] of states) {
      if (old !== key && !value.busy) { states.delete(old); break }
    }
  }
}
async function refresh(owner: SongId, id: SongId) {
  const key = keyFor(owner, id)
  const before = states.get(key) ?? empty
  if (before.busy || before.known) return
  const pending = { ...before, busy: true }
  put(key, pending)
  try {
    let liked: boolean | null = null
    try { liked = readLikeCheck(await ncm.songLikeCheck(id), id) }
    catch { liked = null }
    if (liked === null) {
      const fallback = readLikeCheck(await ncm.likelist(owner), id)
      if (fallback === null) throw new Error('无法读取收藏状态')
      liked = fallback
    }
    if (states.get(key) === pending) {
      if (uid() !== owner) states.delete(key)
      else put(key, { liked, known: true, busy: false })
    }
  } catch {
    if (states.get(key) === pending) put(key, before)
  }
}

/** Shared per-account/per-track state, including in-flight optimistic mutations. */
export function useTrackLike(getId: () => SongId | null | undefined, enabled: () => boolean, onMessage?: (text: string) => void) {
  const key = $derived.by(() => {
    const owner = uid(), id = getId()
    return owner != null && id && enabled() ? keyFor(owner, id) : null
  })
  const state = $derived(key ? states.get(key) ?? empty : empty)
  $effect(() => {
    const owner = uid(), id = getId()
    if (owner != null && id && enabled()) untrack(() => { void refresh(owner, id) })
  })
  async function toggle() {
    const owner = uid(), id = getId()
    if (!enabled() || !id) return
    if (owner == null) { onMessage?.('请先登录'); return }
    const entryKey = keyFor(owner, id)
    if (states.get(entryKey)?.busy) return
    if (!states.get(entryKey)?.known) await refresh(owner, id)
    if (uid() !== owner || getId() !== id || !enabled()) return
    const before = states.get(entryKey) ?? empty
    if (before.busy) return
    if (!before.known) { onMessage?.('无法读取收藏状态，请重试'); return }
    const nextLiked = !before.liked
    const pending = { liked: nextLiked, busy: true, known: true, mutating: true }
    put(entryKey, pending)
    try {
      await ncm.like(id, nextLiked, owner)
      if (states.get(entryKey) === pending) {
        if (uid() !== owner) states.delete(entryKey)
        else put(entryKey, { ...pending, busy: false, mutating: false })
      }
      if (uid() === owner) {
        notifyLikeChange(id)
        if (getId() === id) onMessage?.(nextLiked ? '已收藏' : '已取消收藏')
      }
    } catch {
      if (states.get(entryKey) === pending) put(entryKey, before)
      if (uid() === owner && getId() === id) onMessage?.('收藏失败，已恢复')
    }
  }
  return { get liked() { return state.liked }, get busy() { return state.busy }, get mutating() { return !!state.mutating }, toggle }
}

export function useLike(onMessage?: (text: string) => void) {
  let biliTarget = $state<{ bvid: string; title: string } | null>(null)
  const bili = $derived(player.currentTrack?.source === 'bilibili')
  const bvid = $derived(bili && player.id != null ? String(player.id) : '')
  const shared = useTrackLike(() => player.id, () => !bili, onMessage)
  let biliLiked = $state(false)
  let biliToken = 0
  async function refreshBili(target: string): Promise<void> {
    const token = ++biliToken
    try {
      const result = await loadBiliMembership(target)
      if (token !== biliToken) return
      biliLiked = result.status === 'ok' && result.value.some(folder => folder.selected)
    } catch {
      if (token === biliToken) biliLiked = false
    }
  }
  $effect(() => {
    const target = bvid
    if (!target) { biliToken++; biliLiked = false; return }
    untrack(() => { void refreshBili(target) })
  })
  $effect(() => {
    if (typeof window === 'undefined') return
    const onChange = () => {
      if (player.currentTrack?.source === 'bilibili' && player.id != null) void refreshBili(String(player.id))
    }
    window.addEventListener(BILI_LIBRARY_CHANGE, onChange)
    return () => window.removeEventListener(BILI_LIBRARY_CHANGE, onChange)
  })
  async function toggle() {
    if (!player.id) return
    if (bili) { biliTarget = { bvid: String(player.id), title: player.title }; return }
    await shared.toggle()
  }
  return {
    get liked() { return bili ? biliLiked : shared.liked },
    get busy() { return shared.busy },
    get mutating() { return shared.mutating },
    get bili() { return bili },
    get label() { return bili ? '管理 B 站收藏' : shared.liked ? '取消收藏' : '收藏' },
    get biliTarget() { return biliTarget },
    closeBili() { biliTarget = null },
    toggle,
  }
}
