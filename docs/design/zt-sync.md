# ZT 跨设备同步设计

ZT 账户（HK PocketBase，`https://sync.xubuyuan.top`）的**低频元数据同步**：账号、偏好、收藏、歌单、歌词匹配与端侧密文凭证。音频流和音源抓取始终留在端侧，服务端不中转音频，也不保存明文凭证。

## 1. 服务端底座

表结构以 `infra/hk-pocketbase/pb_migrations/1797900003_align_local_wire.js` 为准，所有集合规则都是
`@request.auth.id != '' && user = @request.auth.id`，软删除用 `deletedAt` 墓碑，增量游标用服务端 `updated`。

| 集合 | 用途 | 唯一键 |
| --- | --- | --- |
| `users` | 账户与同步开关 `syncEnabled` / `platform` / `lastSyncAt` | — |
| `account_prefs` | 账号级偏好（每人一行 JSON `payload` + `schemaVersion`） | `(user)` |
| `favorites` | 跨音源收藏，键为 `trackUid`（`source:id`） | `(user, trackUid)` |
| `playlists` | 自建歌单 `kind=user` / 源平台公开歌单镜像 `kind=mirror` | `(user, name)` / `(user, sourceKind, sourcePlaylistId)` |
| `playlist_tracks` | 歌单曲目与 `meta` 元数据快照 | `(playlist, trackUid)` |
| `lyric_match_prefs` | 逐曲歌词绑定（`bindingId/offsetMs/isManual`） | `(user, trackUid)` |
| `user_secrets` | 音源凭证的端侧 AES-256-GCM 密文信封 | `(user, sourceKind)` |

完整协议不变式见 `infra/hk-pocketbase/README.md` 与可执行参考 `infra/hk-pocketbase/tests/dual-device.mjs`。

## 2. 分阶段范围

### 阶段 1（当前已实现）：账号偏好同步

同步范围：`theme`（明暗）、`accent_theme`（强调色）、`mobile_dock_config`（移动底栏布局/标签/图标）。

- 远端集合：`account_prefs`，每人一行
- 协议字段：`schemaVersion: 1`、`payload: { prefs, updatedAt }`、`originUpdated`
- 触发时机：登录/注册成功、设置变更防抖 1.2s、应用回到前台（30s 节流）、联网恢复、设置页手动「立即同步」
- 冲突策略：**LWW by 内容时间**。`originUpdated` 来自端侧 `localChangedAt`（最后一次本地同步范围设置变化时间）；
  本地时间更新则 push，远端更新则 pull 并应用到本地；内容相同则无变更幂等
- 首次同步：本机尚未记录过远端快照时，若远端已有记录则以远端为准拉取；远端无记录时用本机当前偏好创建
- 离线：变更只更新本地 `zt_sync_meta.localChangedAt`，下次恢复网络/手动同步时补推
- 应用切换：`zt_sync_meta.accountId` 变化时重置远端快照游标，避免把上一个账号的快照当成当前账号
- 失败：保留本地改动与 `lastSnapshot`，状态显示「同步失败」与错误文案（网络、登录失效、字段校验等）
- 应用到本地：写入 `zheting-theme` / `accent_theme` / `mobile_dock_config`，并通过
  `zheting:remote-settings-applied` 事件让 `App.svelte`（主题/强调色）和 `mobile-dock.svelte.ts` 实时更新

配置开关以 `users.syncEnabled` 为准（注册默认开启），设置页开关会同步 PATCH 到服务端；关闭时停止自动同步与手动同步，不影响本地偏好。

### 阶段 2（进行中）：本地曲库（Rust 侧运输层）

进展（2026-12-27）：
- 已完成 Rust 运输层：`schema v3`（`playlists.remote_id`、`sync_state`）、`sync_now` / `sync_status` / `sync_set_session` 命令，push/pull 覆盖 `favorites` / `playlists` / `playlist_tracks`
- 已完成前端接线：`ztAccount.login/register` 在 Tauri 内用同邮箱口令创建或校验本地曲库账号；`sync_set_session` 带 email 把同邮箱本地账号设为 Rust 当前会话（重启后无需明文口令）；`ztSync.syncNow` 在偏好同步后调用 `sync_now`，失败单独显示为「本地曲库」错误，不影响偏好同步；设置页显示「本地曲库待同步 N 条」
- 已完成歌词匹配偏好：`LyricResolver` 手动绑定/偏移/自动记忆/解绑写入 outbox，`sync.rs` 推送与按 `updated` 拉取；手动绑定压过另一台设备的自动命中，解绑走远端墓碑；本地未发送键不覆盖
- 待办：真实双设备收敛验证

目标：把本地 SQLite 的收藏、歌单、歌单曲目、逐曲歌词偏好接到 PocketBase（集合 `favorites` / `playlists` / `playlist_tracks` / `lyric_match_prefs`），移动端布局（`mobile_dock_config`）已由阶段 1 的 `account_prefs` 同步。

#### 已有基础（无需重写）

- `src-tauri/src/db/library.rs`：收藏与歌单 CRUD，均为软删除 + upsert 复活
- `src-tauri/src/db/prefs.rs`：歌词偏好存取，`is_manual` 语义已在 SQL 层保证
- `src-tauri/src/db/outbox.rs`：`sync_outbox` 表与 `pending_count/peek_pending`；收藏/歌单写入已在 `commands.rs` 事务内 enqueue
- `src-tauri/src/commands.rs`：`favorites_list / favorite_* / playlist_* / source_lyric_*` 已存在

#### 实施清单（按顺序）

1. **Schema v3 迁移**（`db/schema.rs`）
   - `sync_state(user_id, cursor, last_sync_at)`：保存远端 `updated` 游标与最近同步时间
   - `playlists.remote_id TEXT`：本地歌单 id ↔ 远端 PocketBase record id 映射
   - 索引：`sync_outbox(user_id, sent_at)` 已有；补充 `favorites/lyric_match_prefs` 的 `updated_at` 索引
2. **补齐 outbox 埋点**
   - `source_lyric_bind / source_lyric_offset / source_lyric_unbind` 与 `LyricResolver` 自动记忆写入时，在事务内 `enqueue(OutboxTarget::LyricMatchPrefs)`
   - 歌单重命名/删除/曲目排序对应 `Playlists` / `PlaylistTracks` 的 upsert/delete 条目
3. **`sync` 模块（Rust）**
   - `RemotePocketBaseTransport`：reqwest + rustls + raw token，`base = https://sync.xubuyuan.top`
   - `push`：按 `peek_pending` 顺序处理 outbox；favorites 按 `trackUid` 查活行/墓碑，复活用 `PATCH deletedAt=""`；playlists 用 `kind=user` + `name` 唯一键并回写 `remote_id`；playlist_tracks 用 `(playlist, trackUid)`；lyric_match_prefs 尊重 `isManual`（远端手动时本地自动命中让位）；成功后写 `sent_at`
   - `pull`：按集合 `updated > cursor`（`filter` 必须整段 `encodeURIComponent`）；跳过 outbox 未发送的键；墓碑写本地软删；手动绑定压过自动；合并后推进 `sync_state.cursor`
   - 幂等：收敛后再同步应为 0 变更
4. **Tauri 命令**
   - `sync_set_session(token, userId, base?)`：前端 ZT 登录后把会话交给 Rust（不落盘明文，仅内存；退出登录清空）
   - `sync_now() -> SyncSummary { pushed, pulled, cursor, lastSyncAt }`
   - `sync_status() -> { configured, pending, lastSyncAt }`
   - 在 `lib.rs` 注册命令；与现有 `local_pending_changes` 共用 outbox 计数
5. **触发与 UI**
   - 触发：应用启动/回到前台/本地写入防抖/手动「立即同步」，复用 `ztSync` 状态机
   - `ZtAccountSettings` 同步卡片扩展：除阶段 1 偏好外显示「收藏 / 歌单 / 歌词绑定」同步范围与待同步条数
   - 错误隔离：Rust 同步失败不影响阶段 1 偏好同步；401/403 提示重新登录
6. **验收**
   - 复用 `infra/hk-pocketbase/tests/dual-device.mjs` 的场景 1–6：A 收藏→B 拉到、B 取消→A 墓碑、复活不重复、歌词手动优先、离线补推幂等、镜像歌单
   - Rust 单测覆盖 push/pull 合并与 outbox 标记；CI `cargo test (windows-x64)` + Android 构建通过
   - 真机：两台设备同账号，A 收藏/改名/改歌词偏移，B 拉取后本地 SQLite 与界面一致

### 阶段 3：镜像歌单与凭证信封

- `playlists(kind=mirror)` + `playlist_tracks.meta`：源账号未登录时仍能浏览公开歌单/收藏快照
- `user_secrets`：端侧派生密钥 AES-256-GCM 加密后的凭证信封，服务端只存取密文
- 设备列表与冲突面板（可选）

## 3. 端侧存储与 UI

本地同步元数据（`localStorage['zt_sync_meta']`）：

```json
{
  "accountId": "pb_user_id",
  "localChangedAt": 1798350000000,
  "lastSyncAt": 1798350000000,
  "lastRemoteUpdated": "2026-12-27 08:00:00.000Z",
  "lastSnapshot": "{\"theme\":\"dark\",...}"
}
```

设置 → 数据 → ZT 账户（PC 设置页与移动端共用 `ZtAccountSettings.svelte`）：

- 未登录：展示登录/邀请码注册表单
- 已登录：邮箱、昵称（如有）、退出登录
- 跨设备同步卡片：
  - 状态：`已关闭` / `尚未同步` / `待同步` / `同步中…` / `已同步` / `同步失败`
  - 开关：`role="switch"`，写服务端 `syncEnabled`
  - 最近同步时间
  - 错误提示（`role="alert"`）
  - 「立即同步」按钮（同步中禁用）
  - 范围说明：当前同步主题、强调色、移动底栏；收藏/歌单/歌词绑定后续接入

## 4. 安全与隐私

- 同步仅上传上述三项账号偏好，不上传音频、播放地址、Cookie 或本地文件
- Token 仅保存在端侧 `zt_account_session`，请求按 `Authorization` 头携带
- 不跨账号读取或覆盖：服务端 owner 规则 + 端侧 `accountId` 检查
- 注销只清理本地会话与同步状态，不清除服务端数据与本地设置
- 服务端未部署 `account_prefs` 集合时，同步会以明确错误提示失败，不影响本地使用
