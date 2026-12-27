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

### 阶段 2（下一步）：本地曲库（Rust 侧运输层）

前端调用 Rust 命令，把本地 SQLite 的 `sync_outbox` 接入 `RemotePocketBaseTransport`：

- `favorites` / `playlists` / `playlist_tracks` / `lyric_match_prefs` 按 `dual-device.mjs` 的 7 条不变式实现 push/pull
- 墓碑只软删、复活用 `PATCH deletedAt=""`、手动歌词绑定压过自动命中、pull 不覆盖未发送 outbox
- 现有 Rust 命令 `favorites_list` / `playlist_list` / `playlist_tracks` / `source_lyric_*` 已具备本地读写和 outbox 埋点，只差运输与命令编排
- 新增命令建议：`sync_now`、`sync_status`、`sync_set_token`（ZT token）等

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
