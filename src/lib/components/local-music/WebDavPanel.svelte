<script lang="ts">
  import { untrack } from 'svelte'
  import Icon from '../ui/Icon.svelte'
  import { localMusic } from '../../stores/local-music.svelte.ts'
  import { webDavHost } from '../../local-music/track-list.ts'

  let { mode = 'connect', onDone }: { mode?: 'connect' | 'manage' | 'edit'; onDone?: () => void } = $props()
  let editing = $state(untrack(() => mode !== 'manage' || !localMusic.webdavConnected))

  async function submit(event: SubmitEvent): Promise<void> {
    event.preventDefault()
    if (await localMusic.connectWebDav()) onDone?.()
  }

  async function rescan(): Promise<void> {
    await localMusic.connectWebDav()
  }

  function disconnect(): void {
    localMusic.disconnectWebDav()
    onDone?.()
  }

  function pickHistory(url: string, username: string): void {
    localMusic.webdavUrl = url
    localMusic.webdavUsername = username
  }
</script>

{#if localMusic.webdavConnected && !editing}
  <div class="local-webdav-manage">
    <p class="local-webdav-pill local-webdav-pill--static">
      <i class="local-webdav-dot" aria-hidden="true"></i> WebDAV · 已连接
      <span>{localMusic.webdavTracks.length} 首</span>
    </p>
    <p class="local-webdav-hint">{localMusic.webdavUrl || '已连接'}</p>
    <div class="local-webdav-actions">
      <button class="local-btn local-btn--secondary" type="button" disabled={localMusic.webdavLoading} onclick={rescan}>
        <Icon name="refresh" size={16} /> {localMusic.webdavLoading ? '扫描中…' : '重新扫描目录'}
      </button>
      <button class="local-btn local-btn--secondary" type="button" onclick={() => editing = true}>编辑连接</button>
      <button class="local-btn local-btn--ghost" type="button" disabled={localMusic.webdavLoading} onclick={disconnect}>断开</button>
    </div>
    {#if localMusic.error || localMusic.message}
      <div class="local-message" class:error={localMusic.error} role="status">{localMusic.error || localMusic.message}</div>
    {/if}
  </div>
{:else}
  <form class="local-webdav-form" onsubmit={submit}>
    <label>
      <span>地址</span>
      <input type="url" bind:value={localMusic.webdavUrl} placeholder="https://example.com/dav/music/" autocomplete="url" />
    </label>
    <label>
      <span>用户名</span>
      <input type="text" bind:value={localMusic.webdavUsername} placeholder="可留空" autocomplete="username" />
    </label>
    <label>
      <span>密码</span>
      <input type="password" bind:value={localMusic.webdavPassword} placeholder="仅保存到本次会话" autocomplete="current-password" />
    </label>
    {#if localMusic.webdavHistory.length}
      <div class="local-webdav-history" aria-label="历史服务器">
        <span>最近使用</span>
        {#each localMusic.webdavHistory as item (`${item.url}\0${item.username}`)}
          <button type="button" title={item.url} onclick={() => pickHistory(item.url, item.username)}>
            {webDavHost(item.url)}{item.username ? ` · ${item.username}` : ''}
          </button>
        {/each}
      </div>
    {/if}
    {#if localMusic.error || localMusic.message}
      <div class="local-message" class:error={localMusic.error} role="status">{localMusic.error || localMusic.message}</div>
    {/if}
    <div class="local-webdav-actions">
      <button class="local-btn local-btn--secondary" type="button" disabled={localMusic.webdavLoading || localMusic.webdavTesting || !localMusic.webdavUrl.trim()} onclick={() => localMusic.testWebDav()}>
        {localMusic.webdavTesting ? '测试中…' : '测试连接'}
      </button>
      <button class="local-btn local-btn--primary" type="submit" disabled={localMusic.webdavLoading || localMusic.webdavTesting || !localMusic.webdavUrl.trim()}>
        <Icon name="link" size={16} /> {localMusic.webdavLoading ? '扫描中…' : localMusic.webdavConnected ? '保存并重新扫描' : '连接'}
      </button>
      {#if localMusic.webdavConnected}
        <button class="local-btn local-btn--ghost" type="button" onclick={() => editing = false}>取消</button>
      {/if}
    </div>
  </form>
{/if}
