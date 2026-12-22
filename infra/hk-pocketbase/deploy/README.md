# 部署与守护（交付块②）

形态：**PocketBase 官方二进制 + systemd**，不上 Docker。
理由：80/443 已经被 1Panel 的 openresty 容器占住，PB 只监听 `127.0.0.1:8090`，公网一律经反代 + HTTPS；
再套一层容器只是多一个要维护的入口。

```
versions.env              锁版本与 SHA-256（唯一事实来源）
lib.sh                    共用函数 + `bash lib.sh --selftest` 模板渲染自检
preflight.sh              只读体检（目标机）
install.sh                首次装机：用户/目录/校验二进制/渲染 unit（不启服务、不迁移）
deploy.sh                 发布：备份 → 停服务 → migrate up → 起服务 → 验收，失败自动回滚
backup.sh                 整库快照到 pb_data 之外
rollback.sh               用快照还原（从不 migrate down）
sync-to-host.sh           工作机侧：把本目录 + 迁移推到目标机（只增不删）
verify.sh                 工作机侧：打 https 的验收，可选跑冒烟/双设备
systemd/pocketbase.service.in
env/pocketbase.env.in
openresty/proxy.conf.in   首选：只写进 1Panel 站点的 proxy/ 目录
openresty/site.conf.in    兜底：不经 1Panel 建站的整站 server 块
openresty/install-proxy.sh 渲染 → openresty -t 通过才 reload
```

## 换行符是部署产物的一部分

仓库里 `core.autocrlf=true` 且原先没有属性文件，**一次 checkout 就会把 `.sh` 变成 CRLF**，
推到目标机上表现为 `bash\r` / `$'\r': command not found`——而且是装机那一步才炸。
本轮已用 `infra/hk-pocketbase/.gitattributes`（只约束这棵子树）把 `*.sh *.js *.mjs *.md *.in *.env *.conf`
钉成 `text eol=lf`，并把 `pb_migrations/` 与 `tests/` 归一重跑验证（见下面的验证矩阵）。

`sync-to-host.sh` 推送前会按字节再查一遍。**检测方式本身是个坑，别再换回去**：

| 写法 | 实测结果 |
| --- | --- |
| `grep -cU $'\r' f` | 纯 LF 文件也报「每行都命中」——CR 进 argv 被 MSYS 吞掉，模式变成空 |
| `awk '/\r/'` | 真 CRLF 文件反而报无——gawk 文本模式先把行尾 CR 吃掉了 |
| `tr -d -c '\r' < f \| wc -c` | 正确（LF→0，CRLF→行数）；`\r` 是 tr 自己的转义，不经 shell 传参 |

## 主机事实（2026-12-22 只读 SSH 实测）

| 项 | 实测值 |
| --- | --- |
| 发行版 / 内核 | Rocky 9.9 (Blue Onyx) / `5.14.0-741.34.1.el9_9.x86_64` |
| systemd | 252 |
| SELinux | **Disabled** —— 所以不需要 `setsebool httpd_can_network_connect`，也不用给 `/var/lib` 下的非标准路径打标签 |
| 内存 / 磁盘 | 3655M 总 / 1782M 可用；`/` 30G 用 17G 余 14G |
| `sqlite3` CLI | **没有** —— 备份因此只能走 PB 接口或冷拷贝，不能假设能 `VACUUM INTO` |
| `pocketbase` 用户 | 没有（`install.sh` 建 system 用户 + nologin） |
| 容器 | `1Panel-openresty-YOJA`（`network_mode: host`）、`ncm-api`、`astrbot`、`hk-dual`、`1Panel-mysql` |
| 端口 | 80/443 = openresty，8443 = sing-box，**8090 空闲** |
| 1Panel 站点布局 | `WEBSITE_DIR=/opt/1panel/www`；`conf.d/<site>.conf` + `sites/<site>/{index,log,ssl,proxy}`；站点配置里 `include /www/sites/<site>/proxy/*.conf;` |
| 现存站点 / 证书 | `blog` `music` `Wedding.xubuyuan.top` `x`；证书都是**单域名** LE（blog、music，到期 2027-01-26），**没有泛域名** |
| `sync.xubuyuan.top` | **已解析到 38.244.14.31（就是这台机）**，但还没有站点目录、没有证书 |
| openresty 自检 | 容器内二进制 `/usr/local/openresty/bin/openresty`，当前 `-t` 通过 |

`network_mode: host` 这条是关键：反代容器和宿主共享网络栈，所以 `proxy_pass http://127.0.0.1:8090`
直接打到宿主上的 PB，不需要额外的 docker 网络。

## PocketBase v0.40.6 部署侧实测

以下都是本机那份 `tmp/pb-dl/bin/pocketbase.exe`（v0.40.6）跑出来的，不是文档转述：

1. 空库 `migrate up` → `Applied` 三行，exit 0。
2. `superuser` 有 `create / update / upsert / delete / ips / otp`；`upsert` 会**静默重置**已有超管的口令，
   所以 `install.sh` 用的是 `create`。
3. 归档校验：官方 `checksums.txt` 里 `linux_amd64` = `0e1f6091…309373f`（与 `versions.env` 一致），
   `checksums.txt` 自身 = `5fb8bb01…c25ef94`。
4. `POST /api/backups` → **204**，并且**忽略客户端传的 key**（传 `{"key":"zt-probe-01"}` 出来的仍是
   `pb_backup_acme_<UTC秒>.zip`，`acme` 是默认 `meta.appName` 的小写）。
5. 快照写在 `<dir>/backups/`，zip 内容只有 `data.db` / `auxiliary.db` / `types.d.ts`。
6. `GET /api/backups` → 200 列表；`DELETE /api/backups/<key>` → 204；
   **`GET /api/backups/<key>` → 403**（裸 token、`Bearer`、HEAD 三种写法都是）
   ⇒ 取回快照只能读本地文件，`backup.sh` 因此是「本机拷贝」而不是「接口下载」。
7. `PATCH /api/settings` → 200，`PUT` → 404；备份字段名是 `backups.cron` 与 `backups.cronMaxKeep`
   （默认 `""` 和 `3`），塞 `maxFiles` 这种名字会被无声忽略。
8. **`--encryptionEnv` 的代价**（三条都实测过）：
   - 服务端带 key 启动、之后不带 → 日志 `invalid settings db data or missing encryption key ""`，进程退出；
   - CLI（`migrate` / `superuser`）少带同一个 flag → 同一句报错，exit 非 0；
   - 换一把 key → `cipher: message authentication failed`。

   结论：**默认不启用**。服务端按设计不存任何可解密的凭证（`user_secrets` 是端侧 AES-GCM 密文），
   这把钥匙换来的收益接近零，风险却是「丢钥匙 = 实例起不来」。要启用就把
   `PB_ENCRYPTION_ENV=PB_ENCRYPTION_KEY` 填进 env，并把值写进 `/opt/pocketbase/env/encryption.env`(0600)——
   `lib.sh` 的 `pb()` 会让每条 CLI 自动带上这个 flag。
9. `/api/health` 返回 `data.canBackup`，适合当发布后的第一项自检。
10. CLI **没有** backup/restore 子命令，也**没有** `--backupsPath` 这类 flag。
    `serve --help` 的完整参数面：`--http --https --origins`，全局
    `--automigrate --dev --dir --encryptionEnv --hooksDir --hooksPool --hooksWatch --indexFallback --migrationsDir --publicDir --queryTimeout`。
11. v0.40.6 的 CHANGELOG 写明 GitHub 是最后一个 release ⇒ `pocketbase update` 一律不用，装什么版本由
    `versions.env` 决定。

## 目标机布局

```
/opt/pocketbase/
  releases/0.40.6/pocketbase     版本化二进制，root:root 0755（服务用户只读，换不了自己的可执行文件）
  current -> releases/0.40.6     回滚 = 翻这个符号链接
  env/pocketbase.env             0640 root:pocketbase，systemd EnvironmentFile，也被 lib.sh source
  env/encryption.env             可选，0600 root:root，只在启用设置加密时存在
  pb_migrations/                 迁移（只增不删）
  repo/                          sync-to-host.sh 推上来的内容
/var/lib/pocketbase/pb_data      0750 pocketbase:pocketbase，PB 自己写 data.db / auxiliary.db / backups/
/var/backups/pocketbase/
  pre-deploy/<UTC时间戳>/        deploy.sh 每次发布前的快照
  manual/<UTC时间戳>/            backup.sh 手工快照
  safety/<UTC时间戳>/            rollback.sh 动手前给「还原前状态」留的兜底
  latest -> 最近一次
```

快照**必须**落在 `pb_data` 之外：`rollback.sh` 是整目录替换 `pb_data` 的，快照放在里面会被自己回滚掉。
（`pb_data/backups/` 里那份 PB 原生存活会被显式保住，见 `rollback.sh` 的 `_keep_backups`。）

## 执行顺序

第 0 步之前的三个待裁决项没定，就一行都别往远端写（见最后一节）。

```bash
# 1) 工作机：先看要推什么（干跑，打印清单 + 归档 SHA-256）
bash infra/hk-pocketbase/deploy/sync-to-host.sh
bash infra/hk-pocketbase/deploy/sync-to-host.sh --apply

# 2) 目标机：只读体检。退出码 0 全过 / 2 只有 WARN / 1 有 FAIL（FAIL 就别发布）
ssh hk
sudo bash /opt/pocketbase/repo/deploy/preflight.sh

# 3) 目标机：装机（建用户、校验并落地二进制、渲染 env + unit、enable，但不启动）
sudo bash /opt/pocketbase/repo/deploy/install.sh --admin-email you@example.com
#    顺带把超管口令写进备份脚本要用的文件（0600，只在目标机上）：
#    printf 'PB_ADMIN_EMAIL=...\nPB_ADMIN_PASS=...\n' | sudo tee /opt/pocketbase/env/backup.env
#    sudo chmod 600 /opt/pocketbase/env/backup.env

# 4) 目标机：首次发布 = 建库 + 跑迁移 + 起服务
sudo bash /opt/pocketbase/repo/deploy/deploy.sh
```

预期输出（第 4 步）：`3/5 migrate up` 段落里 `Applied 1797900001…/002…/003…` 三行 →
`本次实际应用 3 个迁移` → `/api/health` 返回 `{"message":"API is healthy.","code":200,…}` →
`6 张业务集合齐备`。之后再跑 `deploy.sh`，`本次实际应用 0 个迁移` 是正常的（幂等）。

```bash
# 5) 反代：1Panel 里建站点 sync + 证书（DNS-01 自动续期），然后只往 proxy/ 目录塞东西
sudo bash /opt/pocketbase/repo/deploy/openresty/install-proxy.sh            # 干跑，打印渲染结果
sudo PB_DOMAIN=sync.xubuyuan.top bash /opt/pocketbase/repo/deploy/openresty/install-proxy.sh --yes

# 6) 工作机：打 https 验收
PB_DOMAIN=sync.xubuyuan.top bash infra/hk-pocketbase/deploy/verify.sh
#    要连协议层一起验（会目标实例上建 __zt_smoke_* 临时账号并自删）：
PB_DOMAIN=... PB_ADMIN_EMAIL=... PB_ADMIN_PASS=... bash infra/hk-pocketbase/deploy/verify.sh --smoke
```

`install-proxy.sh` 默认**不动 `conf.d`**——那是 1Panel 会重新生成的地方。它只做三件事：把同目录里
已有的 `location ^~ /`（1Panel 默认 `proxy/root.conf`）改名让位（不改名 nginx 会报 duplicate location）、
写入 `proxy/pocketbase.conf`、`openresty -t` 通过才 `reload`；`-t` 不过就不 reload 并打印回滚路径。

后台 `/_/` 默认 `return 404`（同步底座首批只发服务端建好的账号，不需要公网可达的管理面板）。
要开：`sudo PB_ADMIN_PATH_POLICY='    location ^~ /_/ { allow <你的固定IP>; deny all; }' bash …/install-proxy.sh --yes`。

## 回滚

```bash
sudo bash /opt/pocketbase/repo/deploy/rollback.sh                 # 只列快照
sudo bash /opt/pocketbase/repo/deploy/rollback.sh <快照目录> --yes  # 还原数据
sudo bash /opt/pocketbase/repo/deploy/rollback.sh <快照目录> --yes --binary  # 连二进制一起退
```

三条语义要说清楚：

- **从不调用 `migrate down`**。`1797900003` 是有损定稿（v1 按源策略的记录按设计丢弃、字段改名又改类型），
  在有数据的库上 down 会把它打进回不去的中间态。回滚 = 换文件，不是倒着跑迁移。
- 还原前会先给当前状态做一份 `safety/` 快照，失败时它自己就是下一轮回滚的目标（命令会打印出来）。
- 快照类型分 `api`（PB 自己的一致性快照 zip）与 `cold`（服务没在跑时的 tar）；`meta.txt` 里记着
  时间戳、版本、二进制路径、服务状态、`data.db` 大小、当时的迁移文件清单。

## 本轮验证矩阵

| 项 | 状态 | 依据 |
| --- | --- | --- |
| 9 个脚本 `bash -n` | **PASS** | 全部 ok，无输出错误 |
| 4 个模板渲染无残留占位符 | **PASS** | `bash lib.sh --selftest` → selftest: PASS（含「占位符贴正文」的严格检查） |
| `render()` 拒绝含 `\|`/`&`/换行的注入值 | **PASS** | 两条注入用例分别报 `值含有 \| 或 &` / `值是多行` |
| 迁移在空库可重放 | **PASS** | `migrate up` 三行 Applied，exit 0（v0.40.6 本机实跑） |
| 备份/设置/健康端点形状 | **PASS** | 上文实测 4/5/6/7/9 |
| 锁的 SHA-256 | **PASS** | 与官方 `checksums.txt` 一致 |
| 主机事实（SELinux、端口、1Panel 布局、DNS、证书 SAN） | **PASS** | 只读 SSH 取证 |
| systemd unit 真正生效 | **SKIPPED** | 工作机是 Windows，没有 systemd。只做到了模板渲染 + 静态检查 |
| nginx 配置语义 | **SKIPPED** | 按现网 `music.xubuyuan.top` 的配置同构改写；真正的门禁是 `install-proxy.sh` 里的 `openresty -t`（不过就不 reload） |
| 换行归一后迁移与协议没坏 | **PASS** | 全新库重跑：`Applied` 三行 → `smoke.mjs` **24/24**、`dual-device.mjs` **18/18**（exit 0） |
| `sync-to-host.sh` 换行门禁 | **PASS** | 干跑打印「14 个待执行文件，0 个含 CR」；临时塞一个 CRLF 文件后确实 FATAL 且 rc=1 |
| 匿名与坏输入的返回码 | **PASS** | 实测无 token 读 `/api/collections` = **401**、坏 filter = **400**、裸实例 `/_/` = **200**（⇒ 反代那个 404 才真说明 deny 生效）。`verify.sh` 已改成断言确切码 |
| `install/deploy/backup/rollback` 的运行时分支 | **SKIPPED** | 需要 Linux + root，且**本轮未对 hk 做任何写操作**（只读勘察） |

## 待裁决（没定之前不推远端）

1. **域名与证书**：`sync.xubuyuan.top` 的 DNS 已经指到这台机（实测），但没有站点目录也没有证书，
   现有 LE 证书都是单域名、不含它 ⇒ 必须新签一枚（1Panel DNS-01）。要不要用这个名字？
2. **首批账号发放**：v0.40.6 没有自助注册路由（实测），只能超管建号。是你手工建，还是要一个建号脚本？
3. **同步开关**：`users.syncEnabled` 默认给不给新账号开；`/_/` 管理后台保持 404 还是按 IP 白名单放开。
