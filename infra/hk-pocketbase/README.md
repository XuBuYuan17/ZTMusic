# HK PocketBase 低频同步底座

哲听桌面端的**低频元数据同步**底座：账号、跨音源收藏、歌单、歌词匹配偏好、端侧 AES-GCM 密文凭证。
**不做音频流中转**——音源抓取与播放全部留在端侧（`reqwest` + rustls 直连），这里只存元数据。

目标版本：**PocketBase v0.40.6**（已按官方 `checksums.txt` 校验 SHA-256；见 `deploy/versions.env`）。

## 目录

```
pb_migrations/   迁移：users 扩展字段 + 5 张业务集合（含 owner 规则与索引）
tests/smoke.mjs  17 项冒烟验证，可打本机实例也可打远端实例
deploy/          systemd 单元、部署/回滚/备份脚本、反代模板（第 2 轮补齐）
```

## 数据模型

| 集合 | 作用 | 唯一键（含墓碑过滤） |
| --- | --- | --- |
| `users`（内置 auth 集合扩展） | 同步开关与端信息 | — |
| `favorites` | 跨音源收藏 | `(user, source, trackId)` |
| `playlists` | 歌单 | `(user, name)` |
| `playlist_tracks` | 歌单曲目（冗余 title/artist 以便跨音源展示） | `(playlist, source, trackId)` |
| `lyric_match_prefs` | 歌词匹配偏好，`source=''` 为全局默认 | `(user, source)` |
| `user_secrets` | 音源凭证的**端侧密文信封** | `(user, source)` |

每张表带 `created` / `updated`（autodate）与软删除 `deletedAt`；所有规则都是
`@request.auth.id != '' && user = @request.auth.id`。

## 同步协议要点

- **增量游标用 `updated`**：`GET /api/collections/favorites/records?filter=(updated>'<上次游标>')&sort=updated`。
- **删除是软删除**：端侧把 `deletedAt` 置为时间戳当墓碑，其他设备靠它做删除合并；服务端仅超管清理过期墓碑。
- **冲突策略**：last-write-wins by `updated`；端侧 `sync_outbox` 里未上传的变更优先，落库后再拉远端。
- **触发频率**：启动、切回前台、变更防抖 15–30s、手动触发。低频，不做实时。
- **凭证**：`user_secrets.ciphertext` 存的是端侧 AES-256-GCM 密文，主密钥由用户口令派生，服务端不持有明文与密钥。
  刻意**不用** PocketBase 的 `secret`/hash 字段选项——那种字段落库即哈希不可取回，而端侧必须把密文读回来自己解密。

## 在 v0.40.6 上实测确认的四个坑（写规则前先看这里）

1. **filter 里的字符串字面量必须用单引号**。`@request.auth.id != ""` 会被解析成空标识符，
   实测匿名请求 `GET /api/collections/favorites/records` 返回 **200**，owner 隔离直接失效。正确写法：`!= ''`。
2. **date 字段空值落库是空串 `''`，不是 NULL**。所以部分唯一索引的谓词必须写
   `WHERE (\`deletedAt\` IS NULL OR \`deletedAt\` = '')`；只写 `IS NULL` 时索引整条落空，重复记录照插（实测返回 200）。
   另注：索引校验器从 0.40.3 起才允许 WHERE 里带括号表达式。
3. **没有自助注册路由**。二进制里搜不到 `auth-up` / `register`；可用的是 `auth-with-password`、`auth-with-otp`、
   `auth-refresh`、`request-verification` 等。建号只能由超管 `POST /api/collections/users/records`，
   且**必须带 `passwordConfirm`**（漏了会报 `passwordConfirm: Cannot be blank`）。
4. **登录字段名是 `identity`**（不是 `identify`）；**DELETE 成功返回 204**，不是 200。

## 本地验证（无需 docker，不需要 C 编译器）

```bash
# 1) 取二进制（Linux 用 pocketbase_0.40.6_linux_amd64.zip）
curl -sLO https://github.com/pocketbase/pocketbase/releases/download/v0.40.6/pocketbase_0.40.6_windows_amd64.zip
sha256sum -c <(grep windows_amd64 checksums.txt)

# 2) 应用迁移 + 建一次性超管（口令只在本机，tmp/ 已 gitignore）
./pocketbase.exe migrate --dir=tmp/pb-verify/pb_data --migrationsDir=infra/hk-pocketbase/pb_migrations up
./pocketbase.exe superuser --dir=tmp/pb-verify/pb_data create admin@example.invalid '至少12位的一次性口令'

# 3) 起服务并跑冒烟
./pocketbase.exe serve --dir=tmp/pb-verify/pb_data --http=127.0.0.1:8092 \
  --migrationsDir=infra/hk-pocketbase/pb_migrations &
PB_URL=http://127.0.0.1:8092 PB_SUPERUSER_EMAIL=... PB_SUPERUSER_PASS=... \
  node infra/hk-pocketbase/tests/smoke.mjs        # 期望 17/17
```

打远端实例需显式加 `ZT_SMOKE_ALLOW_REMOTE=1`；脚本只创建 `__zt_smoke_*` 前缀的临时账号与数据并在结尾删除，
不删集合、不动既有业务数据。

## 安全默认值

- 监听 `127.0.0.1`，公网只经 openresty 反代 + HTTPS 暴露，**不裸奔**。
- 不放开公开注册（见坑 3），首批账号由服务端发放。
- 仓库内任何脚本/文档都不出现真实口令、Token、私钥；部署参数一律走环境变量。
