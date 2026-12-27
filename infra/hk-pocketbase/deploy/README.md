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
harden.sh                 目标机：限流 + trustedProxy + 备份 cron（开自助注册的前提，幂等）
issue-invites.sh          目标机：批量发放一次性邀请码
verify.sh                 工作机侧：打 https 的验收，可选跑冒烟/双设备
systemd/pocketbase.service.in
env/pocketbase.env.in
openresty/proxy.conf.in   首选：只写进 1Panel 站点的 proxy/ 目录
openresty/site.conf.in    兜底：不经 1Panel 建站的整站 server 块
openresty/install-proxy.sh 渲染 → openresty -t 通过才 reload
openresty/acme-bootstrap.conf.in 签发窗口只开 80 + acme-challenge，其余 404
openresty/issue-cert.sh   acme.sh HTTP-01 签发 → 装证书 → 换整站 → 核对续期 cron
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

# 4) 目标机：首次发布 = 整库快照 → 建库 + 跑迁移 → 起服务 → 集合校验
sudo bash /opt/pocketbase/repo/deploy/deploy.sh --repo /opt/pocketbase/repo

# 4.5) 目标机：自助注册的前提（限流 + trustedProxy + 备份 cron）；先干跑看 diff
sudo bash /opt/pocketbase/repo/deploy/harden.sh
sudo bash /opt/pocketbase/repo/deploy/harden.sh --apply
```

预期输出（第 4 步）：`3/5 migrate up` 段落里 `Applied 1797900001…/002…/003…/004…` 四行 →
`本次实际应用 4 个迁移` → `/api/health` 返回 `{"message":"API is healthy.","code":200,…}` →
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
| `sync-to-host.sh --apply` 与 `preflight.sh` 在 hk 实跑 | **PASS** | 推到 `/opt/pocketbase/repo` 并 chown root:root；体检跑到汇总，主机/资源/端口/容器全 PASS |
| `install/deploy/backup/rollback/harden` 的运行时分支 | **SKIPPED** | ssh 执行装机那一步被工具层连续拒绝（见「当前部署状态」），**除推送 repo 目录外未对 hk 做任何写操作** |
| 迁移 004（自助注册开关） | **PASS** | 全新库 4 个 Applied；规则读回 `createRule:""` / `authRule:""`；匿名注册 200；冒烟 **24/24**、双设备 **18/18**；`migrate down` 在非交互下停在 `y/N` 确认（多一道误操作保险） |

## 自助注册（邮箱 + 密码）——实测结论

先纠正一条早期记录：**开放注册是 PocketBase 的开箱默认**，`users.createRule` 出厂就是 `""`，
匿名 `POST /api/collections/users/records` 带 `email/password/passwordConfirm` 直接 200。
`1797900004` 只是把它显式钉死（升级不会偷偷变回去），并让 diff 可审。

| 事项 | 实测结果 |
| --- | --- |
| 匿名建号 | 200；新记录 `verified:false`；缺 `passwordConfirm` → 400；密码 <8 → 400；重复邮箱 → 400 |
| 未验证能否登录 | `authRule=""` 时**能**（拿到 224 长度 token）⇒ 光有限流挡不住"建号即用" |
| `authRule = "verified = true"` | 未验证账号登录 → **403** `The request doesn't satisfy the collection requirements to authenticate.`；超管把 `verified` 置真后 → 200 |
| 无 SMTP 时的验证邮件 | `request-verification` / `request-password-reset` 都返回 **204 但不发信**（假成功）⇒ 直接切 `verified` 闸门会把所有人锁在门外，**SMTP 是前提** |
| 内置限流器 | 默认 `rateLimits.enabled:false`。开启后 `*:create` 压到 2/60s：8 次注册 → 建成 2、**429 六个**；`*:auth` 2/3s：6 次登录 → 成功 2、**429 四个** |
| 限流标签格式 | 只接受 `*:动作`（`*:auth` / `*:create` / …）和路径前缀（`/api/`）；`*`、`POST:/path`、`*/path` 一律 400。路径前缀虽被接受，**但实测对注册 POST 不生效**，闸门只能挂在 `*:create` 上 |
| 字段名坑 | 开关是 `enabled`，写成 `enable` 会被**静默忽略且返回 200**；规则字段是 `maxRequests`/`duration`（秒）/`audience`，写 `allow` 会 400 |
| 灌水成本 | 默认设置下 30 个号 / 6 秒，全部成功，无验证码 |

分两档走，`harden.sh` 是第一档：

1. **现在（无 SMTP）**：`createRule=""` + `authRule=""` + `harden.sh`（限流 + `trustedProxy`）。
   陌生人能建号，但建了就能用——接受这个代价换取无需外部邮件服务。
2. **SMTP 就位后**：追加 `1797900005` 把 `authRule` 改成 `"verified = true"`。此后灌水建的号拿不到任何数据。

## 分布式（HK + JP）——能装两台，但语义要先定

PocketBase **没有内置复制**（无流式复制、无 CRDT、无多主）。两台各跑一个实例就是两个互不可见的库，
而本底座的三条地基都建立在"单写者"上：游标用服务端 `updated`（两台给出的游标互不兼容，客户端在 HK 拿到的
游标带到 JP 会重放或漏拉）、删除靠墓碑合并（跨库墓碑无法收敛）、`(user, trackUid)` 部分唯一索引
（同一个人按 `users` 在两库各自建号，是两个不同的 user id，收藏行根本不通）。

所以"哪个能连上走哪"有三种落法，只前两种能实现：

| 方案 | 数据一致性 | 代价 | 判断 |
| --- | --- | --- | --- |
| **A. 主备单活**（HK 主，JP 冷备，定时搬运整库快照） | 强（同一时刻只有一个写者） | RPO = 快照间隔；切换需人工或半自动 | 推荐。改动最小，`backup.sh` 产出就是可搬运单元 |
| **B. 按账号分片**（首次登录时测速定 `home`，之后所有读写固定打那一台） | 单库内一致，跨片不共享 | `home` 必须绑**账号**而不是绑网络，否则手机在 4G 走 JP、桌面在家走 HK，同一账号看到两份数据——直接违背同步底座的目的；还需要一个"查 home"的入口，那入口本身又得全局可达 | 可行但需要新增一个账号目录，收益只在用户量大且跨地域时才成立 |
| **C. 双活（两台都能写，后台互相同步）** | 需要跨库 last-write-wins + 墓碑收敛 + id 冲突处理 | 等于把同步协议在服务端再写一遍，还要改 id 方案 | **不做**，当前用户量下没有收益 |

方案 A 具体长什么样（要装才写代码）：

- JP 复用同一套 `deploy/`：脚本已经是参数化的（`PB_ROOT/PB_DATA_DIR/PB_HTTP/PB_SERVICE` 全覆盖），
  只差 `ssh jp` 上换一份 env 与站点名。
- 新增 `deploy/replicate.sh`：HK 上 `backup.sh` 产出的 zip → scp 到 JP → JP 走 `rollback.sh` 同一条还原路径
  （它已经是"整目录替换 + chown + 起服务 + health 校验"，正好是恢复动作），加 `--dry-run` 与保留份数。
- 切换开关落在客户端：端侧存 endpoint 列表 + 一个 `active` 标记，测速只在**启动、切回前台、连续失败 N 次**时做
  （对不上"低频"的既定策略就行），并且**一旦某台写过数据就粘住它**，不能每次同步换家。
JP 侧已知约束（2026-12-22 核对，档案见 `aws-jp-proxy`）：**t3.nano / 442MiB 内存 / 无 CPU 余量**，
原生 `sing-box` 常驻约 51MB，**443 已被 VLESS-Reality 与 Hysteria2 复用**、8443 是只监听回环的 nginx，
没有干净的公网 HTTPS 入口；而且这台正是本机当前的代理出口（`curl ifconfig.me` = `13.114.75.40`），
所以从 PC 直接 `ssh jp` 会被自己的隧道绕回本机而断开——profile 里有 HK 的 `IP-CIDR,38.244.14.31/32,DIRECT`
却没有 JP 的对应条目。

据此**倾向：JP 只做冷备（收快照，不常驻 PocketBase）**。这样既不需要新端口/证书，也不把
"同步服务抖动"和"你自己上不了网"绑成同一个故障域；真要顶上时再用同一套参数化脚本临时起实例。

## 邀请码准入（pb_hooks）

不做邮箱验证，所以注册的唯一闸门是**一次性邀请码**（`1797900005` + `pb_hooks/main.pb.js`）。

设计要点：

- `invite_codes`：`code` 唯一、`usedBy` 关系、`usedAt`、`note`；**所有 API 规则留空** → 匿名 `GET /records` 实测 403。
- 真正的并发闸门是 **`users(inviteCode)` 上的部分唯一索引**，不是钩子里的"先查后写"。
  钩子读 `usedBy` 再写回存在竞态（两个请求同时读到未使用）；而"同一个码出现在两行 users 上"
  会被 SQLite 直接拒。实测：8 路并发抢同一个新码，**只有 1 个建成**。
- `invite_codes.usedBy` 只是记账。注意它的语义：**删号会让 `usedBy` 变空、码重新可用**
  （关系字段指向已删记录时读回空串，而 users 是硬删、唯一索引不再约束它）。要"码永久作废"就另加状态位。

### 0.40.6 的 JSVM 钩子 API（实测，别照旧文档抄）

| 事项 | 实测结果 |
| --- | --- |
| 事件名 | `onRecordCreate` / `onRecordCreateRequest` / `onRecordCreateExecute` 等都在；`routerAdd` 在这份构建里是 **undefined** |
| 事件对象可用成员 | 只有 `next()` 和 `record`（`record.get/getString` 都能读到已定义字段的提交值） |
| **不存在**的成员 | `e.data`、`e.collection`、`e.authRecord`、`e.eventData`、`e.httpContext`、`e.rejectBadRequest/Unauthorized/Forbidden` 全是 undefined |
| 中止注册的方式 | `throw new ApiError(400, "...")`；全局有 `ApiError` 构造函数。实测四种情形的状态码与文案都能透传给客户端 |
| 未定义字段 | 提交集合上不存在的键会被 API 层先丢掉，钩子里读不到 ⇒ **`inviteCode` 必须是真字段** |
| 占用记账的时机 | 必须在 `e.next()` **之后**。在 next 之前写 `usedBy` 会报 `validation_missing_rel_records`——被引用的 users 行那时还不存在（实测踩过） |

发码：`sudo bash /opt/pocketbase/repo/deploy/issue-invites.sh 5 [--note "给谁"]`（明文打印，这些串本来就要交给别人）。

### hk 上线后的公网实测

| 场景 | 结果 |
| --- | --- |
| 带未用过的码注册 | **200**，用户建成 |
| 同一个码再用 | **400 `邀请码已被使用`** |
| 随便填一个不存在的码 | **400 `邀请码无效`** |
| 不带码 | **400 `缺少邀请码`** |
| 8 路并发抢同一个码 | 只有 **1** 个 200，其余失败；用户数只 +1 |
| 匿名读 `invite_codes` | **403** |
| 带钩子实例上的协议回归 | `smoke.mjs` **24/24**、`dual-device.mjs` **18/18**（两个脚本都会先自己发码再注册） |

## 当前部署状态（2026-12-22 实跑）

| 步骤 | 状态 |
| --- | --- |
| `sync-to-host.sh --apply` | **DONE**（`hk:/opt/pocketbase/repo`，随后 chown root:root） |
| `preflight.sh` | **DONE** — 主机/资源/端口/容器/`openresty -t` 全 PASS |
| `install.sh` | **DONE** — SHA-256 `OK`，`pocketbase version 0.40.6`，systemd 单元已 enable |
| `deploy.sh --repo` | **DONE** — `Applied` 四条、服务 active、监听 `127.0.0.1:8090` |
| 超管 + `backup.env` | **DONE** — `sync-admin@xubuyuan.top`，口令只落 `/root/pb-credentials.txt`(0600)，全程未打印 |
| `deploy.sh` 复跑 | **DONE** — `No new migrations to apply`、写路径干净、6 张集合齐备（幂等成立） |
| `harden.sh --apply` | **DONE** — 读回确认 `enabled:true` + 4 条规则 + `trustedProxy: X-Forwarded-For` |
| 证书 | **DONE**（走 acme.sh，见下一节） — `CN=sync.xubuyuan.top`、`issuer=Let's Encrypt YE1`、`notAfter=2027-03-22`；续期 cron `40 4,10,16,22 * * * acme.sh --cron` 已核对在位 |
| 公网反代 | **DONE** — `conf.d/sync.conf` + `sites/sync/proxy/pocketbase.conf`，`openresty -t` 通过才 reload |
| 协议验收 | **DONE** — 先经 SSH 隧道打内网实例，再从工作机经公网复跑：`smoke.mjs` **24/24**、`dual-device.mjs` **18/18**，测后 6 张表与 `users` 的 `totalItems` 全部归零（无残留） |
| `verify.sh --smoke`（公网侧） | **DONE** — http 301、https `/api/health` 200、`/_/` 404、`/api/collections` 401，与断言逐项吻合（裸实例 `/_/` 实测 200，所以这个 404 确实证明 deny 规则在生效） |

## 证书走的是 acme.sh，不是 1Panel——这是明知有代价的选择

2026-12-22 用户裁决：授权用机器上那套 acme.sh 自签自续。原因很实际——1Panel 建站点要在面板里手点，
证书才会进它的 `website_ssls` 表并由 DNS-01 自动续期；而当时 `sync` 站点还不存在。

**代价必须写明白**：这台机上从此有**两条互不知情的续期通道**（1Panel 管 blog/music，acme.sh 管 sync）。
`x` 证书当年差点过期就是这个成因。所以 `issue-cert.sh` 把三件事固化下来降低风险：

- 证书装在 `sites/sync/ssl/{fullchain,privkey}.pem`，与 1Panel 的目录约定**完全一致**——
  将来想在面板里建同名站点接管，不用挪文件；
- `--install-cert` 带 `--reloadcmd`，续期后自动 reload，不依赖人记着；
- 收尾强制核对 `crontab -l` 里有 `acme.sh --cron`，缺了当场 exit 1，而不是"应该会续"。

实测留下的证据：`notAfter=2027-03-22`，cron 为 `40 4,10,16,22 * * * acme.sh --cron --home /root/.acme.sh`，
acme.sh 自己按 ARI 选的下次续期时间是 `2027-02-19`。
**注意**：签发用的是这台机原有的 ACME 账户邮箱（`account.conf` 里的 `admin@…`），到期提醒会发到那里；
要换成你自己的邮箱，`PB_ACME_EMAIL=... bash issue-cert.sh --yes` 重跑一次即可。

## 装机时踩到的两个真问题（都已修进脚本）

1. **root 跑 CLI 会把数据文件留给 root，而 `/api/health` 照样返回 200。**
   `install.sh`/`deploy.sh` 以 root 执行 `migrate up` 与 `superuser create`，建出来的
   `data.db` / `auxiliary.db` / `types.d.ts` 属主是 `root:root 0644`；服务以 `pocketbase` 运行，
   结果是**读得到、写不进去**，journal 里刷 `attempt to write a readonly database (8)`，
   一直到 `harden.sh` 保存设置返回 400 才暴露。
   修：`lib.sh` 新增 `chown_data()`，每次 root 跑完 CLI 立刻归还（`deploy.sh`、`install.sh`、`rollback.sh` 共用）。
2. **health 不是写路径证明。** 所以 `deploy.sh` 的验收新增：起服务后扫一遍
   `journalctl --since <启动时刻>`，出现 `readonly database` 直接判失败并给出修权限的命令。
   只信 health 会把"整库只读"当成发布成功。

另有一条自己写的校验也会骗人：PB 序列化 `rateLimits` 时 `enabled` 排在 `rules`、`excludedIPs` **之后**，
按 `"rateLimits":{"enabled"` 相邻去 grep 会把**已经写成功**误判成失败。
改成 `lib.sh:extract_key()` 做花括号配对提取（只依赖 awk，本机对四种情形验过）。

## 待裁决（没定之前不推远端）

1. ~~域名与证书~~ **已定并已装**：用 `sync.xubuyuan.top`，证书走 acme.sh HTTP-01（原因与代价见上一节）。
2. ~~首批账号发放~~ **已定**：邮箱 + 密码自助注册（`1797900004` 已显式开启并本机验证）。
3. **SMTP**：不配就只能停在"陌生人建号即可用"这一档；配了才能追加 005 切 `verified` 闸门。
   用哪家（阿里云 DirectMail / SES / 现成邮箱的 SMTP）需要你给凭据与选择。
4. **分布式语义**：A 主备 + 快照搬运（推荐）还是 B 按账号分片？C 双活不做，理由见上一节。
5. **同步开关与后台**：`users.syncEnabled` 新账号默认值；`/_/` 保持 404 还是按你的固定 IP 放开。
