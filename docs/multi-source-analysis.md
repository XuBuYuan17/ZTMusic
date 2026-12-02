# 多音源架构分析与设计

**文档日期**：2025-01-XX  
**状态**：架构分析阶段

## 1. 现有架构分析

### 1.1 ZTMusic 当前状态

#### 核心模块

**播放链路**：
```
页面/组件 → musicService → MusicProvider → ncm 端点客户端 → API
                ↓
            player store → url-resolver → engine (双 Audio 预加载)
```

**关键文件**：
- `src/lib/music/service.ts` — musicService 门面，已注册网易云 Provider
- `src/lib/music/provider.ts` — Provider 契约（能力型，只强制 search）
- `src/lib/music/providers/netease.ts` — 网易云 Provider 实现
- `src/lib/player/url-resolver.ts` — URL 获取策略（约 596 行）
- `src/lib/stores/player.svelte.ts` — 播放状态机（约 1000+ 行）
- `src/lib/types/music.ts` — 领域中立模型

**歌曲模型**（`src/lib/types/music.ts`）：
```typescript
interface Song {
  id: SongId
  providerId: ProviderId
  sourceId: SongId
  name: string
  artists: Artist[]
  album?: Album
  durationMs: number
  coverUrl: string
  source?: TrackSource
  
  // 兼容字段（播放器仍在用）
  ar: LegacyArtistRef[]
  al: LegacyAlbumRef
  dt: number
  picUrl: string
}
```

**现有音源能力**：
- ✅ 网易云官方 API（standard/higher/exhigh/lossless）
- ✅ unblock 解灰
- ✅ match 匹配音源
- ✅ 旧版 `/song/url` fallback
- ✅ 官方 fallback URL 模板
- ✅ 本地音乐（`local:*` ID）
- ✅ WebDAV（`webdav:*` ID）
- ⚠️ **可拔插音源插件**（`player/source-plugins.ts`，框架已存在）

**URL 解析策略**（`url-resolver.ts`）：
1. 预取缓存（内存）
2. IndexedDB 持久缓存
3. Phase 1 快速出声（standard/higher/偏好）
4. Phase 2 unblock
5. match 解灰
6. 旧版 API
7. **用户配置的可拔插音源**（`resolveWithSourcePlugins`）
8. 试听片段
9. 官方 fallback 模板

**数据库**（`src/lib/db/`）：
- SQLocal（OPFS SQLite）优先，降级到 IndexedDB
- API 缓存（`cache.ts`）：TTL 在 `cache-ttl.ts`，完整 Cookie 参与缓存键
- URL 缓存：`dbCache.urlGetEntry / urlSetEntry`
- 本地曲库：`local-music/storage.ts`

**Rust 后端**（`src-tauri/src/api.rs`）：
- `api_request` IPC：HTTP 代理，白名单 host（`music.xubuyuan.top` / `music.163.com` 等）
- SSRF 防护：精确匹配 host，拒绝非标准端口
- 自动加 Referer: `https://music.163.com/`
- POST 表单编码，Cookie 走 header

#### 现有多音源框架

**已存在但未充分利用**：`src/lib/player/source-plugins.ts`

```typescript
// url-resolver.ts 第 387-401 行
if (isActive() && activeUrls().length <= 2) {
  const pluginCandidates = await resolveWithSourcePlugins({
    providerId: 'netease',
    sourceId: id,
    quality: preferredLevel,
  }, { signal, isStale, stopAfterFirst: false })
  // ...
}
```

当前只在官方链路较弱时（≤2 个 URL）才调用，避免每首歌都请求第三方。

**歌曲 ID 体系**：
- `SongId` 类型：`string | number`
- 本地音乐：`local:${uuid}`
- WebDAV：`webdav:${path}`
- 网易云：纯数字
- **已经支持字符串 ID**，可直接扩展为 `bilibili:${bvid}` 等

### 1.2 Bili Music 参考实现

**许可证**：MIT（Copyright 2026 Jmiao11）

**技术栈**：Tauri 2 + Rust + Vue 3

**核心模块**：
- `src-tauri/src/guest_playurl.rs` — 游客身份取流（buvid3/buvid4 + WBI 签名）
- `src-tauri/src/search.rs` — B 站搜索 + 本地重排
- `src-tauri/src/wbi.rs` — WBI 签名实现
- `src-tauri/src/proxy.rs` — Axum 本地流代理（支持 Range）
- `src-tauri/src/audio_cache.rs` — 音频缓存管理
- `src-tauri/src/lyrics.rs` — 歌词自动匹配（调用第三方 API）

**游客取流流程**：
1. 访问首页拿 `buvid3`，调用 SPI 补领 `buvid4`（缺任一项都走 SPI）
2. 通过 WBI 签名请求 `/x/web-interface/wbi/view` 获取视频信息
3. 通过 WBI 签名请求 `/x/player/wbi/playurl` 获取音频直链
4. 音质档位：AAC 192k/132k/64k（`qn=30280/30232/30216`）
5. 全程游客身份，不依赖登录态

**搜索重排算法**（`search.rs`）：
```rust
// 四项加权打分
score = coverage_score * 0.6      // 关键词覆盖率（主信号）
      + duration_score * 0.2       // 时长合理性
      + exact_phrase_score * 0.15  // 精确短语命中
      + position_score * 0.05      // B 站原始位次
```

覆盖率用 `|K∩T| / |K|`，避免误杀带长前缀的精确匹配。

**歌词匹配**（`lyrics/matching.rs`）：
- 调用第三方 API（落月 API）搜索歌词
- 标题相似度 + 歌手匹配 + 时长相似度
- 支持手动匹配、时间轴校准

**多 P / 合集处理**：
- 视频信息包含 `pages: Vec<VideoPage>`
- 合集作为一个条目收藏，播放时按分 P 展开
- 分 P 切换时更新标题和进度

### 1.3 BBPlayer 参考实现

**许可证**：MIT（Copyright 2025 Roitium）

**技术栈**：React Native + Expo + Media3（Android）

**核心功能**：
- 导入网易云/QQ 音乐歌单，自动在 B 站匹配对应曲目
- 逐字歌词自动匹配（网易云/QQ 音乐/酷狗）
- B 站收藏夹、合集、分 P 视频管理
- 本地歌单、播放记录、WebDAV 云同步

**跨平台匹配逻辑**（需进一步分析具体实现）：
- 歌曲标题标准化（简繁体、大小写、标点）
- 歌手名称匹配
- 时长相似度
- 版本识别（原唱/翻唱/Live/Remix）
- 用户手动纠正

**目录结构**：
```
apps/mobile/src/
  services/     # 业务逻辑层
  db/           # Drizzle ORM
  screens/      # 页面
packages/
  orpheus/      # Media3 播放引擎
  splash/       # LRC/SPL 歌词解析
```

---

## 2. 架构设计

### 2.1 总体原则

1. **网易云继续负责**：
   - 每日推荐、私人 FM
   - 歌曲元数据（歌手、专辑、封面）
   - 歌单、收藏、关注
   - 歌词
   - 现有已实现的业务功能

2. **哔哩哔哩作为可选扩展音源**：
   - 在平台及内容授权允许的范围内提供播放资源
   - 仅提供音频流，不替代元数据
   - 默认禁用，用户主动启用

3. **哲听负责**：
   - 统一歌曲身份
   - 音源匹配与调度
   - 播放控制
   - 用户交互
   - 多端同步

### 2.2 歌曲模型扩展

**现有模型已足够**，`Song` 接口已包含：
- `providerId` / `sourceId`：外部平台身份
- `source?: TrackSource`：来源类型
- `SongId` 支持字符串

**新增字段**（可选）：
```typescript
interface Song {
  // ... 现有字段
  
  /** 用户手动选择的音源 */
  preferredSource?: {
    providerId: string
    sourceId: SongId
  }
  
  /** 外部音源映射（一首歌可关联多个平台） */
  externalSources?: ExternalSource[]
}

interface ExternalSource {
  providerId: string
  sourceId: SongId
  matchScore: number
  matchedAt: number
  manuallyConfirmed: boolean
}
```

### 2.3 音源映射缓存

**数据库表设计**（SQLite / IndexedDB）：
```sql
CREATE TABLE source_mappings (
  ncm_id INTEGER PRIMARY KEY,
  bilibili_bvid TEXT,
  bilibili_cid INTEGER,
  match_score REAL,
  match_method TEXT,  -- 'auto' | 'manual'
  matched_at INTEGER,
  last_verified INTEGER,
  metadata TEXT       -- JSON: {title, artist, duration}
);

CREATE INDEX idx_bilibili_bvid ON source_mappings(bilibili_bvid);
```

### 2.4 Bilibili Provider 实现

**新建文件**：`src/lib/music/providers/bilibili.ts`

```typescript
import { defineMusicProvider } from '../provider.ts'
import type { Song, SearchResult, PlayStream, StreamOptions } from '../../types/music.ts'

export function createBilibiliProvider() {
  return defineMusicProvider({
    id: 'bilibili',
    name: '哔哩哔哩',
    
    async search(query: string, options?: SearchOptions): Promise<SearchResult> {
      // 调用 Rust 端 bilibili_search IPC
      // 返回符合 Song 模型的结果
    },
    
    async getStream(id: SongId, options?: StreamOptions): Promise<PlayStream> {
      // 调用 Rust 端 bilibili_playurl IPC
      // 返回游客直链
    },
    
    async getTracks(ids: SongId[]): Promise<Song[]> {
      // 批量获取视频信息
    }
  })
}
```

**Rust 后端**：`src-tauri/src/bilibili/`
```rust
// mod.rs
pub mod guest_client;
pub mod search;
pub mod wbi;

// guest_client.rs
pub struct BilibiliGuestClient {
    client: reqwest::Client,
    guest_identity: RwLock<Option<GuestIdentity>>,
    wbi_cache: RwLock<Option<CachedWbiKey>>,
}

impl BilibiliGuestClient {
    pub async fn resolve_playurl(
        &self,
        bvid: &str,
        quality: AudioQuality,
    ) -> Result<PlayStream, String> {
        // 1. 确保游客身份（buvid3 + buvid4）
        // 2. 获取 WBI 签名密钥
        // 3. 请求 view API 获取 cid
        // 4. 请求 playurl API 获取音频直链
        // 5. 验证直链可用性（HEAD 请求）
    }
}

// Tauri Commands
#[tauri::command]
async fn bilibili_search(
    state: State<'_, AppState>,
    keyword: String,
) -> Result<Vec<BilibiliVideo>, String> {
    state.bilibili_client.search(&keyword).await
}

#[tauri::command]
async fn bilibili_playurl(
    state: State<'_, AppState>,
    bvid: String,
    quality: String,
) -> Result<PlayStream, String> {
    state.bilibili_client.resolve_playurl(&bvid, quality.into()).await
}
```

### 2.5 跨平台匹配算法

**新建文件**：`src/lib/music/matcher.ts`

```typescript
interface MatchCandidate {
  providerId: string
  sourceId: SongId
  title: string
  artist: string
  durationMs: number
  source: string
}

interface MatchResult {
  candidate: MatchCandidate
  score: number
  breakdown: {
    titleSimilarity: number
    artistSimilarity: number
    durationSimilarity: number
    versionConsistency: number
    sourceReliability: number
  }
}

export async function matchSong(
  reference: Song,
  candidates: MatchCandidate[],
): Promise<MatchResult[]> {
  const results: MatchResult[] = []
  
  for (const candidate of candidates) {
    const titleScore = computeTitleSimilarity(
      normalizeTitle(reference.name),
      normalizeTitle(candidate.title)
    )
    
    const artistScore = computeArtistSimilarity(
      reference.artists.map(a => a.name),
      [candidate.artist]
    )
    
    const durationScore = computeDurationSimilarity(
      reference.durationMs,
      candidate.durationMs
    )
    
    const versionScore = checkVersionConsistency(
      reference.name,
      candidate.title
    )
    
    const sourceScore = getSourceReliability(candidate.providerId)
    
    const totalScore = 
      titleScore * 0.35 +
      artistScore * 0.30 +
      durationScore * 0.15 +
      versionScore * 0.15 +
      sourceScore * 0.05
    
    results.push({
      candidate,
      score: totalScore,
      breakdown: {
        titleSimilarity: titleScore,
        artistSimilarity: artistScore,
        durationSimilarity: durationScore,
        versionConsistency: versionScore,
        sourceReliability: sourceScore,
      }
    })
  }
  
  return results.sort((a, b) => b.score - a.score)
}

function normalizeTitle(title: string): string {
  // 1. Unicode 标准化（NFC）
  // 2. 简繁体转换
  // 3. 大小写统一
  // 4. 移除常见装饰（【】、《》、()中的说明）
  // 5. 标点符号标准化
}

function computeTitleSimilarity(a: string, b: string): number {
  // Levenshtein 距离 或 Jaro-Winkler
  // 返回 0-1 分数
}

function checkVersionConsistency(refTitle: string, candTitle: string): number {
  const refVersion = extractVersion(refTitle)
  const candVersion = extractVersion(candTitle)
  
  // 版本标签一致 → 1.0
  // 一个有版本标签一个没有 → 0.5
  // 版本标签冲突 → 0.0
}

function extractVersion(title: string): {
  isLive: boolean
  isRemix: boolean
  isCover: boolean
  isInstrumental: boolean
  isAccelerated: boolean
} {
  // 正则提取版本标签
}
```

**匹配阈值**（初始工程参数）：
- ≥ 0.90：自动匹配
- 0.75-0.89：显示候选
- 0.60-0.74：要求用户确认
- < 0.60：不自动匹配

### 2.6 播放调度器

**新建文件**：`src/lib/player/source-resolver.ts`

```typescript
export class SourceResolver {
  async resolvePlayableSource(
    song: Song,
    preferredQuality: string,
    signal?: AbortSignal,
  ): Promise<PlayableSourceResult> {
    // 1. 检查用户手动指定音源
    if (song.preferredSource) {
      const result = await this.trySource(
        song.preferredSource.providerId,
        song.preferredSource.sourceId,
        preferredQuality,
        signal
      )
      if (result.success) return result
    }
    
    // 2. 查询已验证的音源映射缓存
    const cachedMapping = await db.getMappings(song.id)
    for (const mapping of cachedMapping) {
      if (!this.isProviderEnabled(mapping.providerId)) continue
      const result = await this.trySource(
        mapping.providerId,
        mapping.sourceId,
        preferredQuality,
        signal
      )
      if (result.success) return result
    }
    
    // 3. 按优先级尝试启用的 Provider
    const providers = this.getEnabledProviders()
    for (const provider of providers) {
      if (signal?.aborted) break
      
      // 如果是外部音源，先匹配再获取流
      if (provider.id !== song.providerId) {
        const matched = await this.matchAndResolve(
          song,
          provider,
          preferredQuality,
          signal
        )
        if (matched.success) {
          // 缓存映射
          await db.saveMapping(song.id, provider.id, matched.sourceId, matched.score)
          return matched
        }
      } else {
        // 本平台直接获取
        const result = await this.trySource(
          provider.id,
          song.sourceId,
          preferredQuality,
          signal
        )
        if (result.success) return result
      }
    }
    
    // 4. 所有音源均失败
    throw new Error('No playable source available')
  }
  
  private async matchAndResolve(
    song: Song,
    provider: MusicProvider,
    quality: string,
    signal?: AbortSignal,
  ): Promise<PlayableSourceResult> {
    // 1. 搜索候选
    const searchResult = await provider.search(
      `${song.name} ${song.artists[0]?.name || ''}`,
      { songLimit: 10 }
    )
    
    // 2. 匹配评分
    const matches = await matchSong(song, searchResult.songs)
    
    // 3. 尝试得分最高的候选
    for (const match of matches) {
      if (match.score < 0.60) break
      const result = await this.trySource(
        match.candidate.providerId,
        match.candidate.sourceId,
        quality,
        signal
      )
      if (result.success) {
        return { ...result, matchScore: match.score }
      }
    }
    
    return { success: false }
  }
}
```

### 2.7 UI 集成

#### 设置页面（`src/lib/pages/Settings.svelte`）

新增「音源管理」部分：
```svelte
<section>
  <h3>音源管理</h3>
  
  <SettingItem>
    <Toggle bind:checked={settings.sources.netease.enabled}>
      网易云音乐
    </Toggle>
    <Priority value={settings.sources.netease.priority} />
  </SettingItem>
  
  <SettingItem>
    <Toggle bind:checked={settings.sources.bilibili.enabled}>
      哔哩哔哩（实验性）
    </Toggle>
    <Priority value={settings.sources.bilibili.priority} />
    <Description>
      在平台授权范围内提供播放资源。需要游客身份或 B 站 Cookie。
    </Description>
  </SettingItem>
  
  <SettingItem>
    <Toggle bind:checked={settings.sources.local.enabled}>
      本地音乐
    </Toggle>
  </SettingItem>
  
  <SettingItem>
    <Toggle bind:checked={settings.sources.autoFallback}>
      智能音源选择
    </Toggle>
    <Description>
      当主音源不可用时，自动尝试其他音源
    </Description>
  </SettingItem>
  
  <Button on:click={clearMappingCache}>
    清除音源匹配缓存
  </Button>
</section>
```

#### 播放器增强（`src/lib/components/PlayerControls.svelte`）

新增音源切换菜单：
```svelte
<ContextMenu>
  <MenuItem>
    <Icon name="source" />
    当前音源：{currentSource}
  </MenuItem>
  
  {#if availableSources.length > 1}
    <MenuGroup label="切换音源">
      {#each availableSources as source}
        <MenuItem on:click={() => switchSource(source)}>
          {source.providerName}
          {#if source.matchScore}
            <Badge>{(source.matchScore * 100).toFixed(0)}%</Badge>
          {/if}
        </MenuItem>
      {/each}
    </MenuGroup>
  {/if}
  
  <MenuItem on:click={rematchSources}>
    重新匹配音源
  </MenuItem>
</ContextMenu>
```

---

## 3. 实施计划

### 阶段 1：基础架构（1-2 周）

**目标**：建立多音源框架，不破坏现有功能

- [ ] 扩展数据库 schema（`source_mappings` 表）
- [ ] 实现 `SourceResolver` 核心调度逻辑
- [ ] 实现 `Matcher` 匹配算法
- [ ] 编写单元测试（匹配算法、标题标准化）
- [ ] 添加设置项（音源启用/禁用、优先级）

**验收**：
- 网易云现有功能零回归
- 匹配算法测试覆盖常见场景
- 设置页面可切换音源（但 Bilibili Provider 未实现）

### 阶段 2：Bilibili Provider（2-3 周）

**目标**：实现 Bilibili 游客取流

**Rust 端**：
- [ ] `src-tauri/src/bilibili/mod.rs` 模块入口
- [ ] `src-tauri/src/bilibili/guest_client.rs` 游客身份管理
- [ ] `src-tauri/src/bilibili/wbi.rs` WBI 签名实现
- [ ] `src-tauri/src/bilibili/search.rs` 搜索与重排
- [ ] Tauri Commands：`bilibili_search` / `bilibili_playurl`
- [ ] 单元测试（WBI 签名、游客身份）

**前端**：
- [ ] `src/lib/music/providers/bilibili.ts` Provider 实现
- [ ] 在 `musicService` 注册 Bilibili Provider
- [ ] 集成到 `SourceResolver`

**验收**：
- 能搜索 B 站音乐区视频
- 游客身份能获取音频直链
- 播放器能播放 B 站音源
- 网易云歌曲能自动匹配到 B 站（≥90% 分数）

### 阶段 3：UI 集成与用户体验（1 周）

**目标**：完善交互与反馈

- [ ] 设置页面音源管理 UI
- [ ] 播放器音源切换菜单
- [ ] 匹配进度指示（搜索中/匹配中）
- [ ] 匹配结果确认对话框（60-89% 分数）
- [ ] 手动选择音源对话框
- [ ] 音源切换 Toast 提示

**验收**：
- 用户能启用/禁用 Bilibili 音源
- 播放时能看到当前音源
- 自动匹配失败时能手动选择
- 切换音源流畅无卡顿

### 阶段 4：测试与优化（1 周）

**目标**：性能、稳定性、边界情况

- [ ] 性能测试（歌单加载、匹配速度）
- [ ] 边界情况测试（网络断开、音源失效）
- [ ] 多端同步兼容性测试
- [ ] 数据迁移测试（旧数据升级）
- [ ] 内存泄漏检查
- [ ] GitHub Actions 构建验证

**验收**：
- 匹配不阻塞 UI
- 切歌竞态处理正确
- 旧版本升级无数据丢失
- Windows / Linux 构建通过

---

## 4. 技术细节

### 4.1 Bilibili WBI 签名

参考 `bili-music` 实现（`src-tauri/src/wbi.rs`）：

```rust
pub fn sign_parameters(
    params: BTreeMap<String, String>,
    mixin_key: &str,
    wts: u64,
) -> String {
    let mut sorted = params;
    sorted.insert("wts".to_owned(), wts.to_string());
    
    let query = sorted
        .iter()
        .map(|(k, v)| format!("{}={}", k, urlencoding::encode(v)))
        .collect::<Vec<_>>()
        .join("&");
    
    let to_sign = format!("{}{}", query, mixin_key);
    let w_rid = format!("{:x}", md5::compute(to_sign));
    
    format!("{}&w_rid={}", query, w_rid)
}
```

### 4.2 游客身份管理

```rust
struct GuestIdentity {
    buvid3: String,
    buvid4: Option<String>,
    b_nut: Option<String>,
    fetched_at: Instant,
}

impl GuestIdentity {
    fn is_valid(&self) -> bool {
        self.buvid3.len() >= 32 
            && self.buvid4.is_some()
            && self.fetched_at.elapsed() < Duration::from_secs(3600)
    }
    
    fn cookie_header(&self) -> String {
        let mut parts = vec![format!("buvid3={}", self.buvid3)];
        if let Some(ref buvid4) = self.buvid4 {
            parts.push(format!("buvid4={}", buvid4));
        }
        if let Some(ref b_nut) = self.b_nut {
            parts.push(format!("b_nut={}", b_nut));
        }
        parts.join("; ")
    }
}
```

### 4.3 匹配算法细节

**标题标准化**：
```typescript
function normalizeTitle(title: string): string {
  let normalized = title
    .normalize('NFC')  // Unicode 标准化
    .toLowerCase()
    .replace(/[　\s]+/g, ' ')  // 空格标准化
    .replace(/[《》【】「」『』]/g, '')  // 移除书名号
    .replace(/[（(].*?[)）]/g, '')  // 移除括号内容（可选，需判断）
    .replace(/[,，、·・\-_]+/g, ' ')  // 标点符号标准化
    .trim()
  
  // 简繁体转换（需引入库，或使用简单映射表）
  normalized = convertToSimplified(normalized)
  
  return normalized
}
```

**歌手匹配**：
```typescript
function computeArtistSimilarity(
  refArtists: string[],
  candArtists: string[]
): number {
  if (refArtists.length === 0 || candArtists.length === 0) return 0
  
  const refNormalized = refArtists.map(normalizeArtist)
  const candNormalized = candArtists.map(normalizeArtist)
  
  // Jaccard 相似度
  const intersection = refNormalized.filter(a => 
    candNormalized.some(b => a === b || levenshtein(a, b) <= 2)
  ).length
  
  const union = new Set([...refNormalized, ...candNormalized]).size
  
  return intersection / union
}

function normalizeArtist(name: string): string {
  return name
    .normalize('NFC')
    .toLowerCase()
    .replace(/[\s·・]/g, '')
    .replace(/^ft\.?|^feat\.?/i, '')
}
```

**时长相似度**：
```typescript
function computeDurationSimilarity(
  refMs: number,
  candMs: number
): number {
  const diffMs = Math.abs(refMs - candMs)
  const diffSeconds = diffMs / 1000
  
  // 允许误差：
  // ±3 秒内 → 1.0
  // ±10 秒内 → 0.8
  // ±30 秒内 → 0.5
  // >30 秒 → 0.0
  if (diffSeconds <= 3) return 1.0
  if (diffSeconds <= 10) return 0.8
  if (diffSeconds <= 30) return 0.5
  return 0.0
}
```

### 4.4 性能优化

**避免高并发匹配**：
```typescript
// 播放器触发匹配时
async function ensureSourceForTrack(song: Song): Promise<void> {
  // 1. 仅当前歌曲立即匹配
  if (!song.externalSources || song.externalSources.length === 0) {
    await sourceResolver.resolvePlayableSource(song, preferredQuality)
  }
  
  // 2. 下一首低优先级预匹配
  const nextSong = queue.getNext()
  if (nextSong && shouldPrefetch(nextSong)) {
    queueMicrotask(() => {
      sourceResolver.resolvePlayableSource(nextSong, preferredQuality, { priority: 'low' })
    })
  }
  
  // 3. 其他歌曲不匹配，按需解析
}
```

**请求合并**：
```typescript
class SourceResolver {
  #pendingRequests = new Map<SongId, Promise<PlayableSourceResult>>()
  
  async resolvePlayableSource(song: Song, ...args): Promise<PlayableSourceResult> {
    const existing = this.#pendingRequests.get(song.id)
    if (existing) return existing
    
    const promise = this.#doResolve(song, ...args)
    this.#pendingRequests.set(song.id, promise)
    
    promise.finally(() => {
      this.#pendingRequests.delete(song.id)
    })
    
    return promise
  }
}
```

---

## 5. 风险与缓解

### 5.1 平台授权风险

**风险**：Bilibili 游客取流可能受到风控限制或 API 变更

**缓解**：
- 仅作为可选扩展音源，默认禁用
- 保留网易云原有路径，不影响核心功能
- 实现完善的失败回退机制
- 明确告知用户实验性质

### 5.2 匹配准确率风险

**风险**：自动匹配可能匹配到错误版本（Live/翻唱）

**缓解**：
- 高阈值自动匹配（≥90%）
- 中等分数要求用户确认（60-89%）
- 支持用户手动选择和纠正
- 持久化用户确认的映射

### 5.3 性能风险

**风险**：匹配算法可能阻塞 UI

**缓解**：
- 仅当前歌曲立即匹配
- 其他歌曲按需匹配
- 匹配结果持久化，避免重复计算
- Rust 端处理计算密集任务

### 5.4 数据兼容性风险

**风险**：现有用户数据升级失败

**缓解**：
- 版本化迁移脚本
- 新表不影响现有表结构
- 迁移前备份数据
- 迁移测试覆盖旧版本数据

---

## 6. 许可证与复用声明

### 6.1 bili-music（MIT）

**来源**：https://github.com/Jmiao11/bili-music  
**Commit**：待确认（确保为 MIT 许可证版本）  
**许可证**：MIT License (Copyright 2026 Jmiao11)

**复用模块**：
- WBI 签名算法（`src-tauri/src/wbi.rs`）
- 游客身份管理逻辑（`src-tauri/src/guest_playurl.rs`）
- 搜索重排算法（`src-tauri/src/search.rs`）

**修改说明**：
- 适配 ZTMusic 现有架构
- 移除 Vue 前端依赖
- 集成到现有 Provider 体系

### 6.2 BBPlayer（MIT）

**来源**：https://github.com/bbplayer-app/BBPlayer  
**Commit**：待确认  
**许可证**：MIT License (Copyright 2025 Roitium)

**参考设计**（不直接复用代码）：
- 跨平台匹配业务逻辑
- 歌词自动匹配流程
- 用户手动纠正机制

---

## 附录 A：现有文件清单

### 需要修改的文件

- `src/lib/music/service.ts` — 注册 Bilibili Provider
- `src/lib/stores/player.svelte.ts` — 集成 SourceResolver
- `src/lib/db/init.ts` — 添加 source_mappings 表
- `src/lib/pages/Settings.svelte` — 音源管理 UI
- `src/lib/components/PlayerControls.svelte` — 音源切换菜单
- `src-tauri/src/main.rs` — 注册 Bilibili Commands
- `src-tauri/Cargo.toml` — 添加依赖（reqwest, md5, urlencoding）

### 新增文件

**前端**：
- `src/lib/music/providers/bilibili.ts`
- `src/lib/music/matcher.ts`
- `src/lib/player/source-resolver.ts`
- `src/lib/db/mappings.ts`

**Rust**：
- `src-tauri/src/bilibili/mod.rs`
- `src-tauri/src/bilibili/guest_client.rs`
- `src-tauri/src/bilibili/wbi.rs`
- `src-tauri/src/bilibili/search.rs`

**测试**：
- `src/lib/music/matcher.test.ts`
- `src-tauri/src/bilibili/wbi.test.rs`

**文档**：
- `docs/THIRD_PARTY_LICENSES.md` — 第三方许可证声明
- `docs/multi-source-guide.md` — 用户使用指南

---

## 下一步

1. **确认参考项目 Commit**：
   - bili-music：选择 MIT 许可证下的稳定 commit
   - BBPlayer：记录参考的设计概念

2. **开发分支**：
   - 从 `main` 创建 `feature/multi-source` 分支
   - 保留现有未提交改动（已有 LX 音源实现）

3. **原子 Commit 策略**：
   - Commit 1: 数据库 schema + 匹配算法（纯逻辑，可测试）
   - Commit 2: Rust Bilibili 模块（独立可编译）
   - Commit 3: 前端 Provider + SourceResolver
   - Commit 4: UI 集成
   - Commit 5: 测试与文档

4. **远程构建验证**：
   - 推送到 `feature/multi-source` 触发 GitHub Actions
   - 验证 Windows / Linux 构建通过
   - 下载 Artifacts 实机测试

**待办**：创建技术设计评审会议，确认架构方案后开始实施。
