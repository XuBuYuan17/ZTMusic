# 多音源架构实施状态报告（更新）

**日期**：2025-01-XX  
**分支**：`feature/multi-source-bilibili`  
**状态**：✅ 匹配算法完成并通过全部测试

---

## ✅ 最新进展

### 阶段 1：基础架构（30% → 完成匹配算法）

**✅ 匹配算法实现**（已完成）：
- ✅ `src/lib/music/matcher.ts`（430 行）
- ✅ `src/lib/music/matcher.test.ts`（全部测试通过）
- ✅ LCS + Levenshtein 双重相似度计算
- ✅ 智能标题标准化（移除装饰词、歌手后缀）
- ✅ 版本识别（Live/Remix/翻唱/钢琴版等 9 种）
- ✅ **官方发布识别**（"官方"、"Official"、"MV" → +0.1 加分）
- ✅ 版本标签生成（UI 显示用）

**关键设计决策**：
1. **保留翻唱、改编版本**：
   - 用户反馈："有的 UP 主版本唱得很好听，我觉得也可以保留"
   - 实现：降低歌手相似度权重（25%），调整时长阈值，不严格惩罚版本差异
   - 效果：钢琴版、翻唱版等都会出现在候选列表，带版本标签

2. **官方发布加分**：
   - 用户反馈："有的 UP 主会发布官方的 MV"
   - 实现：识别"官方"、"Official"、"MV"等关键词，音源可靠性 +0.1
   - 效果：官方 MV 分数更高，优先显示

3. **UI 显示版本标签**：
   - 歌曲封面加上哔哩哔哩小图标
   - 显示版本标签（Live / 翻唱 / 钢琴版等）
   - 让用户明确知道这是 B 站音源和具体版本

**测试结果**：
```
✅ 文本标准化通过
✅ LCS 通过
✅ Levenshtein 距离通过
✅ 标题相似度通过
✅ 歌手相似度通过
✅ 时长相似度通过
✅ 版本识别通过
✅ 完整匹配通过
✅ 边界情况通过
✅ 实际场景通过（Live、长标题、翻唱）

🎉 所有测试通过！
```

**Git 提交**：
- Commit `15a7c3b`: "feat(matcher): implement cross-platform song matching algorithm"

---

## 🚧 进行中

### 阶段 1：基础架构（继续）

**下一步任务**：
- [ ] 数据库 `source_mappings` 表设计
- [ ] 实现映射缓存 CRUD
- [ ] `SourceResolver` 音源调度器骨架
- [ ] 设置项（音源启用/禁用、优先级）

**预计完成**：本周内

---

## 📊 整体进度

| 阶段 | 进度 | 状态 |
|------|------|------|
| 项目分析 | ✅ 100% | 已完成 |
| 架构设计 | ✅ 100% | 已完成 |
| **阶段 1：基础架构** | **🔄 30%** | **进行中** |
| ├─ 匹配算法 | ✅ 100% | **已完成** |
| ├─ 数据库表 | ⏳ 0% | 待实施 |
| ├─ SourceResolver | ⏳ 0% | 待实施 |
| └─ 设置系统 | ⏳ 0% | 待实施 |
| 阶段 2：Bilibili Provider | ⏳ 0% | 待实施 |
| 阶段 3：UI 集成 | ⏳ 0% | 待实施 |
| 阶段 4：测试与优化 | ⏳ 0% | 待实施 |

**总体进度**：约 **25%**（架构设计 + 匹配算法）

---

## 🎯 匹配算法亮点

### 1. 双重相似度计算
```typescript
// LCS（最长公共子序列）侧重子序列匹配
// Levenshtein（编辑距离）侧重字符级匹配
titleScore = lcsScore * 0.6 + levenshteinScore * 0.4
```

### 2. 智能标题标准化
- 移除书名号、方括号：`《告白气球》` → `告白气球`
- 移除歌手名后缀：`告白气球 - 周杰伦` → `告白气球`
- 移除装饰词：`【HD】官方MV` → （空）

### 3. 版本识别与保留
- 识别 9 种版本类型：Live / Remix / 翻唱 / 钢琴版 / 吉他版 / 伴奏 / 加速 / 减速 / 原声
- 不同版本不会被直接拒绝，而是通过版本一致性分数区分（0.6-1.0）
- 生成 `versionTag` 供 UI 显示

### 4. 官方发布识别
```typescript
function isOfficialRelease(title: string): boolean {
  return /官方|official|正版|authorized/.test(title.toLowerCase())
}

// 官方发布 +0.1 分（最高 1.0）
sourceScore = baseScore + (isOfficial ? 0.1 : 0)
```

### 5. 实际场景测试
- ✅ 原唱 vs Live 版本（保留，分数 ≥ 0.6）
- ✅ 长标题匹配（`【HD】JJ林俊杰 - 可惜没如果【官方MV】`）
- ✅ 翻唱版（保留，分数 ≥ 0.5，带"翻唱"标签）

---

## 🎨 UI 集成计划

### 歌曲卡片增强（封面左下角小图标）
```svelte
<div class="song-cover">
  <img src={song.coverUrl} alt={song.name} />
  
  {#if song.providerId === 'bilibili'}
    <div class="source-badge">
      <img src="/icons/bilibili-logo.svg" alt="哔哩哔哩" />
    </div>
  {/if}
  
  {#if song.versionTag}
    <div class="version-tag">{song.versionTag}</div>
  {/if}
</div>
```

### 播放器音源切换菜单
```svelte
<ContextMenu>
  <MenuItem>
    <Icon name="source" />
    当前音源：<Badge color="bilibili">哔哩哔哩</Badge>
    {#if versionTag}<Chip>{versionTag}</Chip>{/if}
  </MenuItem>
  
  {#if availableSources.length > 1}
    <MenuGroup label="切换音源">
      {#each availableSources as source}
        <MenuItem on:click={() => switchSource(source)}>
          <SourceIcon provider={source.providerId} />
          {source.providerName}
          {#if source.versionTag}
            <Chip size="sm">{source.versionTag}</Chip>
          {/if}
          <Badge>{(source.matchScore * 100).toFixed(0)}%</Badge>
        </MenuItem>
      {/each}
    </MenuGroup>
  {/if}
</ContextMenu>
```

---

## 📝 下一步行动

**立即任务**（本周）：
1. ✅ 匹配算法实现 ✅
2. ⏳ 数据库 `source_mappings` 表
3. ⏳ `SourceResolver` 骨架
4. ⏳ 设置项设计

**中期目标**（2-3 周）：
- Rust Bilibili 模块（游客取流、WBI 签名）
- 前端 Bilibili Provider
- 能搜索 B 站并自动匹配

**验收标准**：
- ✅ 匹配准确率符合预期（高置信度 ≥ 0.80）
- ✅ 保留翻唱、改编版本
- ✅ 官方发布优先显示
- ⏳ 网易云现有功能零回归
- ⏳ Windows / Linux 构建通过

---

**最后更新**：2025-01-XX  
**Git 分支**：`feature/multi-source-bilibili`  
**最新提交**：`15a7c3b` (feat: matcher algorithm)
