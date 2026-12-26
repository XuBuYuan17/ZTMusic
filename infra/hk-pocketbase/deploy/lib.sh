# shellcheck shell=bash
# 部署脚本共用的工具函数。由 install.sh / deploy.sh / backup.sh / rollback.sh source，
# 不单独执行（`bash lib.sh --selftest` 除外，它只跑本地纯文本的模板渲染自检）。

PB_DEPLOY_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PB_HOST_ENV=${PB_HOST_ENV:-/opt/pocketbase/env/pocketbase.env}

log()  { printf '[%s] %s\n' "$(date -u +%FT%TZ)" "$*"; }
warn() { printf '[%s] WARN: %s\n' "$(date -u +%FT%TZ)" "$*" >&2; }
die()  { printf '[%s] FATAL: %s\n' "$(date -u +%FT%TZ)" "$*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "缺少命令：$1"; }

require_linux() {
  [ "$(uname -s)" = Linux ] || die "这一步只能在目标 Linux 主机上执行（当前 $(uname -s)）。工作机侧请先跑 deploy/sync-to-host.sh"
}

require_root() {
  [ "$(id -u)" -eq 0 ] || die "需要 root 运行（当前 uid=$(id -u)）"
}

load_env() {
  [ -r "$PB_HOST_ENV" ] || die "读不到 $PB_HOST_ENV —— 目标机上先执行 install.sh 生成它"
  set -a
  # shellcheck disable=SC1090
  . "$PB_HOST_ENV"
  set +a
}

# pocketbase 全局 flag 拼在一个地方，服务与 CLI 必须一致：
# --encryptionEnv 只在服务端传、CLI 漏传时，CLI 会直接 `invalid settings db data or
# missing encryption key` 退出（v0.40.6 实测），所以这里统一带上。
pb_flags() {
  printf -- '--dir=%s\n' "$PB_DATA_DIR"
  printf -- '--migrationsDir=%s\n' "$PB_MIGRATIONS_DIR"
  if [ -n "${PB_ENCRYPTION_ENV:-}" ]; then
    printf -- '--encryptionEnv=%s\n' "$PB_ENCRYPTION_ENV"
  fi
}

# pb <子命令...>  例：pb migrate up
pb() {
  local -a flags=()
  while IFS= read -r line; do flags+=("$line"); done < <(pb_flags)
  # shellcheck disable=SC2086
  "$PB_BIN" "$@" "${flags[@]}"
}

# 模板渲染：把 @KEY@ 换成同名环境变量的值；渲染后仍有残留占位符就报错退出。
# 只依赖 sed，不依赖 envsubst（最小化装机上 gettext 不一定在）。
render() {
  local src=$1 dst=$2
  [ -r "$src" ] || die "找不到模板 $src"
  local exprs=() key val
  for key in $PB_RENDER_KEYS; do
    val=${!key:-}
    case "$val" in
      *'|'* | *'&'*) die "$key 的值含有 | 或 &，会写坏 sed 替换——改掉再跑" ;;
      *$'\n'*) die "$key 的值是多行，模板注入只支持单行" ;;
    esac
    exprs+=(-e "s|@$key@|$val|g")
  done
  sed "${exprs[@]}" "$src" > "$dst.tmp"
  if grep -q '@[A-Z][A-Z0-9_]*@' "$dst.tmp"; then
    warn "以下占位符没有被替换：$(grep -o '@[A-Z][A-Z0-9_]*@' "$dst.tmp" | sort -u | tr '\n' ' ')"
    rm -f "$dst.tmp"
    die "模板渲染不完整：$src"
  fi
  mv "$dst.tmp" "$dst"
}

# 把数据目录归还给服务账号。
# 必须每次 root 跑 CLI 之后都调一次：install/deploy 都以 root 执行 `migrate up` 与 `superuser create`，
# 新建出来的 data.db / auxiliary.db / types.d.ts 就归 root，而服务以 $PB_USER 运行，
# 结果是「/api/health 正常 200 但任何写入都失败」——2026-12-22 在 hk 上真实踩过（readonly database (8)）。
chown_data() {
  [ -d "$PB_DATA_DIR" ] || return 0
  chown -R "$PB_USER:$PB_GROUP" "$PB_DATA_DIR"
  find "$PB_DATA_DIR" -type d -exec chmod 0750 {} +
  find "$PB_DATA_DIR" -type f -exec chmod 0640 {} +
}

# 服务在跑就用 PocketBase 自己的备份接口（保证 SQLite 一致性快照）；
# 没在跑才允许冷拷贝数据目录。
service_active() {
  systemctl is-active --quiet "${PB_SERVICE:-pocketbase}" 2>/dev/null
}

# 等到 /api/health 返回 200，最多 timeout 秒
wait_health() {
  local url=${1:-http://127.0.0.1:${PB_HTTP_PORT:-8090}/api/health} timeout=${2:-30} i
  for ((i = 0; i < timeout * 2; i++)); do
    if curl -fsS --max-time 2 "$url" >/dev/null 2>&1; then return 0; fi
    sleep 0.5
  done
  return 1
}

pb_http_port() { printf '%s\n' "${PB_HTTP##*:}"; }

# 按花括号配对从 JSON 里取出某个顶层对象的完整值（只依赖 awk，目标机不保证有 jq/python）。
# 不要按 `"键":{"紧邻字段"` 去 grep：PB 的序列化顺序不稳定，实测 rateLimits 里
# `enabled` 排在 `rules`/`excludedIPs` 之后，按顺序写校验会误判成"没写进去"。
extract_key() { # extract_key <json> <键>
  printf '%s' "$1" | awk -v k="\"$2\":{" '
    { i = index($0, k) }
    i > 0 {
      s = substr($0, i + length(k) - 1); d = 0; out = ""
      for (c = 1; c <= length(s); c++) {
        ch = substr(s, c, 1); out = out ch
        if (ch == "{") d++
        else if (ch == "}") { d--; if (d == 0) break }
      }
      print out; exit
    }'
}

# ---------------------------------------------------------------------------
# 本地自检：只验证模板渲染这一步（不 systemd、不 nginx、不 SSH）
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--selftest" ]; then
  PB_RENDER_KEYS='PB_VERSION PB_ROOT PB_BIN PB_DATA_DIR PB_MIGRATIONS_DIR PB_BACKUP_DIR
    PB_USER PB_GROUP PB_HTTP PB_HTTP_PORT PB_SERVICE PB_SERVE_ARGS PB_BACKUP_KEEP PB_ENCRYPTION_ENV PB_HOOKS_DIR
    PB_SITE PB_DOMAIN PB_SITE_DIR PB_SITE_DIR_NGINX PB_WEBSITE_DIR PB_UPSTREAM_URL PB_ADMIN_PATH_POLICY'
  export PB_VERSION=0.40.6 PB_ROOT=/opt/pocketbase PB_BIN=/opt/pocketbase/current/pocketbase \
    PB_DATA_DIR=/var/lib/pocketbase/pb_data PB_MIGRATIONS_DIR=/opt/pocketbase/pb_migrations \
    PB_BACKUP_DIR=/var/backups/pocketbase PB_USER=pocketbase PB_GROUP=pocketbase PB_BACKUP_KEEP=7 \
    PB_HTTP=127.0.0.1:8090 PB_HTTP_PORT=8090 PB_SERVICE=pocketbase PB_ENCRYPTION_ENV= PB_HOOKS_DIR=/opt/pocketbase/pb_hooks \
    PB_SERVE_ARGS='--dir=/var/lib/pocketbase/pb_data --migrationsDir=/opt/pocketbase/pb_migrations --http=127.0.0.1:8090 --automigrate=false' \
    PB_SITE=sync PB_DOMAIN=sync.xubuyuan.top PB_SITE_DIR=/opt/1panel/www/sites/sync \
    PB_SITE_DIR_NGINX=/www/sites/sync \
    PB_WEBSITE_DIR=/opt/1panel/www PB_UPSTREAM_URL=http://127.0.0.1:8090 \
    PB_ADMIN_PATH_POLICY='    location ^~ /_/ { return 404; }'
  # 渲染用的目标路径不在这几个模板里，所以给渲染后的内容做占位符残留检查
  out=$(mktemp -d)
  rc=0
  for t in systemd/pocketbase.service.in env/pocketbase.env.in \
           openresty/proxy.conf.in openresty/site.conf.in openresty/acme-bootstrap.conf.in; do
    if [ ! -r "$PB_DEPLOY_DIR/$t" ]; then echo "FAIL  模板缺失 $t"; rc=1; continue; fi
    if ! render "$PB_DEPLOY_DIR/$t" "$out/$(basename "$t")" 2>/dev/null; then
      echo "FAIL  渲染失败 $t"; rc=1; continue
    fi
    if grep -qE '[A-Za-z0-9]@PB_[A-Z0-9_]+@|@PB_[A-Z0-9_]+@[A-Za-z0-9]' "$out/$(basename "$t")"; then
      echo "FAIL  $t 的占位符贴着正文，sed 替不干净：$(grep -oE '.?@PB_[A-Z0-9_]+@.?' "$out/$(basename "$t")" | sort -u | tr '\n' ' ')"
      rc=1; continue
    fi
    n=$(grep -c '@PB_' "$out/$(basename "$t")" || true)
    if [ "$n" != "0" ]; then echo "FAIL  $t 渲染后仍残留 $n 处占位符"; rc=1; continue; fi
    echo "OK    $t"
  done
  echo '--- 渲染出的 unit ---'
  cat "$out/pocketbase.service.in" 2>/dev/null
  echo '--- 渲染出的 proxy ---'
  cat "$out/proxy.conf.in" 2>/dev/null
  rm -rf "$out"
  [ "$rc" -eq 0 ] && echo "selftest: PASS" || echo "selftest: FAIL"
  exit "$rc"
fi
