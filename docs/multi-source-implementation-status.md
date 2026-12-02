# 多音源架构实施状态报告（最新）

**日期**：2025-01-XX  
**分支**：`feature/multi-source-bilibili`  
**状态**：✅ 阶段 1 基础架构 70% 完成

---

## ✅ 最新进展

### 阶段 1：基础架构（70% 完成）

#### ✅ 匹配算法（100%）
- ✅ `src/lib/music/matcher.ts`（457 行，全部测试通过）
- ✅ LCS + Levenshtein 双重相似度
- ✅ 官方发布识别与加分
- ✅ 版本识别与标签生成
- ✅ 保留翻唱、改编版本

#### ✅ 数据库表（100%）
- ✅ `src/lib/db/mappings.ts`（316 行）
- ✅ `source_mappings` 表设计与实现
- ✅ 索引优化（主键 + 查询索引）
- ✅ CRUD API 完整
- ✅ 统计信息接口

**表结构**：
```sql
CREATE TABLE source_mappings (
  ncm_id INTEGER NOT NULL,
  provider_id TEXT NOT NULL,
  source_id TEXT NOT NULL,
  match_score REAL NOT NULL,
  match_method TEXT NOT NULL,  -- 'auto' | 'manual'
  matched_at INTEGER NOT NULL,
  metadata TEXT NOT NULL,       -- JSON
  PRIMARY KEY (ncm_id, provider_id)
)
```

**API**：
- `saveSourceMapping(ncmId, mapping)` - 保存映射
- `getSourceMappings(ncmId)` - 获取所有映射（按分数排序）
- `getSourceMappingByProvider(ncmId, providerId)` - 获取指定 Provider
- `deleteSourceMapping(ncmId, providerId)` - 删除映射
- `clearAllSourceMappings()` - 清除所有（返回删除数量）
- `getSourceMappingsStats()` - 统计信息

#### ✅ SourceResolver 音源调度器（100%）
- ✅ `src/lib/player/source-resolver.ts`（367 行）
- ✅ 统一音源调度和失败回退
- ✅ 请求合并（避免重复匹配）
- ✅ 取消支持（AbortSignal）
- ✅ 音源设置管理

**核心功能**：
```typescript
// 解析可播放音源
const result = await sourceResolver.resolvePlayableSource(song, quality, {
  signal: abortSignal,
  preferredProviderId: 'bilibili',
})

// 返回：{ success, url, level, providerId, sourceId, matchScore, versionTag }
```

**解析策略**：
1. 检查用户指定的首选 Provider
2. 查询已验证的音源映射缓存
3. 按优先级尝试启用的 Provider
4. 本平台直接获取，跨平台自动匹配
5. 匹配成功后保存映射
6. 所有音源失败返回错误

**音源设置**：
```typescript
interface SourceSettings {
  enabledProviders: string[]  // 按优先级排序，默认 ['netease']
  autoFallback: boolean       // 自动失败回退，默认 true
  prefetchNext: boolean       // 下一首预解析，默认 true
}
```

#### ⏳ 设置系统集成（30%）
- ✅ 音源设置数据结构
- ✅ 存储在 localStorage
- ⏳ UI 集成（待实施）

---

## 📊 整体进度

| 阶段 | 进度 | 状态 |
|------|------|------|
| 项目分析 | ✅ 100% | 已完成 |
| 架构设计 | ✅ 100% | 已完成 |
| **阶段 1：基础架构** | **✅ 70%** | **接近完成** |
| ├─ 匹配算法 | ✅ 100% | 已完成 |
| ├─ 数据库表 | ✅ 100% | 已完成 |
| ├─ SourceResolver | ✅ 100% | 已完成 |
| └─ 设置系统 | 🔄 30% | 进行中 |
| 阶段 2：Bilibili Provider | ⏳ 0% | 待实施 |
| 阶段 3：UI 集成 | ⏳ 0% | 待实施 |
| 阶段 4：测试与优化 | ⏳ 0% | 待实施 |

**总体进度**：约 **40%**（架构 + 匹配算法 + 数据库 + 调度器）

---

## 🎯 本次提交

### Git Commits
```
58f0e0d feat(multi-source): add source mappings DB and resolver
185bd8b docs: update implementation status - matcher algorithm completed
59cf13d feat(matcher): implement cross-platform song matching algorithm
56e7333 docs: multi-source architecture analysis and design
```

### 文件统计
```
src/lib/music/matcher.ts           | 457 lines
src/lib/music/matcher.test.ts      | 330 lines
src/lib/db/mappings.ts             | 316 lines
src/lib/player/source-resolver.ts  | 367 lines
src/lib/db/init.ts                 | 修改（添加表初始化）
docs/                              | 3 files
```

**总计新增**：约 1,500 行代码

---

## 🚀 下一步计划

### 阶段 1 收尾（本周内）
- [ ] 设置页面 UI（音源管理）
- [ ] 音源优先级拖拽排序
- [ ] 清除映射缓存按钮
- [ ] 验证网易云现有功能零回归

### 阶段 2：Bilibili Provider（2-3 周）

**Rust 后端**：
- [ ] `src-tauri/src/bilibili/mod.rs` - 模块入口
- [ ] `src-tauri/src/bilibili/guest_client.rs` - 游客身份管理
- [ ] `src-tauri/src/bilibili/wbi.rs` - WBI 签名
- [ ] `src-tauri/src/bilibili/search.rs` - 搜索与重排
- [ ] Tauri Commands: `bilibili_search` / `bilibili_playurl`

**前端**：
- [ ] `src/lib/music/providers/bilibili.ts`
- [ ] 注册到 `musicService`
- [ ] 集成到 `SourceResolver`

**Cargo 依赖**：
- [ ] `md5` - WBI 签名
- [ ] `urlencoding` - 参数编码

---

## 💡 架构亮点

### 1. 请求合并
避免同一首歌多次触发匹配：
```typescript
// 第一次调用：创建请求
const result1 = resolver.resolvePlayableSource(song, quality)

// 第二次调用（同一首歌）：复用第一次的 Promise
const result2 = resolver.resolvePlayableSource(song, quality)

// result1 === result2（同一个 Promise）
```

### 2. 智能缓存
匹配成功后自动保存映射，下次直接使用：
```typescript
// 第一次：自动匹配（搜索 + 匹配 + 验证）
await resolver.resolvePlayableSource(song, quality)
// → 保存到 source_mappings

// 第二次：直接从缓存获取
await resolver.resolvePlayableSource(song, quality)
// → 直接使用缓存的 sourceId
```

### 3. 取消支持
支持用户快速切歌：
```typescript
const controller = new AbortController()

resolver.resolvePlayableSource(song, quality, {
  signal: controller.signal
})

// 用户切歌
controller.abort()  // 取消所有进行中的网络请求
```

### 4. 优先级策略
灵活的音源优先级配置：
```typescript
// 用户配置
settings.enabledProviders = ['netease', 'bilibili', 'local']

// 解析时按顺序尝试
// 1. netease（如果是网易云歌曲，直接获取）
// 2. bilibili（查缓存 → 匹配 → 获取流）
// 3. local（如果有本地文件）
```

---

## 🎨 UI 预览（待实施）

### 设置页面 - 音源管理
```
┌─────────────────────────────────────┐
│ 音源管理                             │
├─────────────────────────────────────┤
│                                      │
│ [✓] 网易云音乐          [优先级: 1] │
│ [✓] 哔哩哔哩（实验性）   [优先级: 2] │
│ [✓] 本地音乐            [优先级: 3] │
│                                      │
│ [✓] 智能音源选择（自动失败回退）      │
│ [✓] 下一首预解析                     │
│                                      │
│ [清除音源匹配缓存]  (已缓存 128 首)  │
│                                      │
│ 统计信息：                           │
│ - 总映射数：128                      │
│ - 自动匹配：120                      │
│ - 手动匹配：8                        │
│ - 哔哩哔哩：115                      │
│                                      │
└─────────────────────────────────────┘
```

### 播放器 - 音源切换菜单
```
┌─────────────────────────────────┐
│ 当前音源：🅱️ 哔哩哔哩  [钢琴版]   │
├─────────────────────────────────┤
│ 切换音源：                       │
│                                  │
│ ○ 网易云音乐                     │
│   无可用音源                     │
│                                  │
│ ● 🅱️ 哔哩哔哩  [钢琴版]  95%     │
│   BV1234567890                   │
│   当前播放                       │
│                                  │
│ ○ 🅱️ 哔哩哔哩  [原唱]    88%     │
│   BV0987654321                   │
│                                  │
│ [重新匹配音源]                   │
└─────────────────────────────────┘
```

### 歌曲卡片 - 音源标识
```
┌──────────────────────────┐
│ ┌──────────────────────┐ │
│ │                      │ │
│ │   [封面图片]         │ │
│ │                      │ │
│ │  🅱️ [钢琴版]  ←─┐    │ │
│ └──────────────────────┘ │
│ 告白气球                 │
│ 周杰伦                   │
└──────────────────────────┘
   └─ 音源标识 + 版本标签
```

---

## 📝 技术债务

1. **完整的浏览器环境测试**：
   - 当前测试只验证模块加载
   - 需要在浏览器环境中测试 SQLite 读写

2. **Provider 切换时的状态管理**：
   - 当前切换 Provider 后需要恢复
   - 可能影响其他并发请求

3. **映射缓存过期策略**：
   - 当前映射永久有效
   - 未来可添加 TTL 或版本管理

4. **错误处理细化**：
   - 区分网络错误、匹配失败、音源失效
   - 提供更友好的错误提示

---

## 🎓 关键决策记录

### 决策 1：映射表设计
**问题**：一首歌对应多个音源，如何设计主键？

**方案 A**：自增 ID + 唯一索引  
**方案 B**：复合主键 (ncm_id, provider_id)  

**选择**：方案 B  
**理由**：
- 一首歌在同一 Provider 只有一个"最佳"音源
- 复合主键天然防止重复
- 查询性能更好（主键即索引）

### 决策 2：请求合并策略
**问题**：用户快速切歌时，会触发多次同一首歌的解析请求

**方案 A**：每次都发新请求（简单）  
**方案 B**：请求合并，复用 Promise（节省资源）  

**选择**：方案 B  
**理由**：
- 避免重复的网络请求和匹配计算
- 用户快速切歌时性能更好
- 通过 Map 管理进行中的请求

### 决策 3：设置存储位置
**问题**：音源设置存在哪里？

**方案 A**：SQLite settings 表  
**方案 B**：localStorage  

**选择**：方案 B  
**理由**：
- 设置读取频繁，localStorage 更快
- SQLite 可能不可用时降级方案更简单
- 设置数据量小（< 1KB）

---

**最后更新**：2025-01-XX  
**Git 分支**：`feature/multi-source-bilibili`  
**最新提交**：`58f0e0d` (feat: source mappings DB and resolver)  
**下一里程碑**：Bilibili Provider 实现
