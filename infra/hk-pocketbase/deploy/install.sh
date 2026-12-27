#!/usr/bin/env bash
# 首次安装（在目标机上以 root 执行）：
#   建系统用户/目录 → 校验 SHA-256 → 落地版本化二进制 → 渲染 env + systemd unit → enable
# 本脚本**不启服务、不跑迁移**：那两件事在 deploy.sh 里，且顺序是「先备份再 migrate up」。
#
#   ssh hk
#   sudo bash /opt/pocketbase/repo/deploy/install.sh
#   sudo bash /opt/pocketbase/repo/deploy/install.sh --admin-email you@example.com   # 顺带建超管
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"
# shellcheck disable=SC1091
. "$HERE/versions.env"

require_linux
require_root

ADMIN_EMAIL=""
while [ $# -gt 0 ]; do
  case "$1" in
    --admin-email) ADMIN_EMAIL=${2:-}; shift 2 ;;
    *) die "未知参数：$1" ;;
  esac
done

# 可覆盖的装机参数（默认值就是 hk 上定下来的布局）
PB_ROOT=${PB_ROOT:-/opt/pocketbase}
PB_DATA_DIR=${PB_DATA_DIR:-/var/lib/pocketbase/pb_data}
PB_MIGRATIONS_DIR=${PB_MIGRATIONS_DIR:-$PB_ROOT/pb_migrations}
PB_HOOKS_DIR=${PB_HOOKS_DIR:-$PB_ROOT/pb_hooks}
PB_BACKUP_DIR=${PB_BACKUP_DIR:-/var/backups/pocketbase}
PB_USER=${PB_USER:-pocketbase}
PB_GROUP=${PB_GROUP:-pocketbase}
PB_HTTP=${PB_HTTP:-127.0.0.1:8090}
PB_SERVICE=${PB_SERVICE:-pocketbase}
PB_BACKUP_KEEP=${PB_BACKUP_KEEP:-7}
PB_ENCRYPTION_ENV=${PB_ENCRYPTION_ENV:-}
PB_ARCHIVE_PATH=${PB_ARCHIVE_PATH:-}
PB_BIN=$PB_ROOT/current/pocketbase

if [ -n "$PB_ENCRYPTION_ENV" ]; then
  [ -r "$PB_ROOT/env/encryption.env" ] || die "启用了设置加密（PB_ENCRYPTION_ENV=$PB_ENCRYPTION_ENV），但 $PB_ROOT/env/encryption.env 不存在——先写它（0600 root:root，一行 KEY=<32字符>）。这把钥匙之后要跟着备份一起离开这台机，丢了或换了一把，实例就起不来"
  warn "已启用设置加密：deploy/backup/rollback 里每条 CLI 都会自动带上 --encryptionEnv，别再手工敲"
fi

need curl
need sha256sum
need sed
need systemctl

log "账号与目录"
getent group "$PB_GROUP" >/dev/null || groupadd --system "$PB_GROUP"
id -u "$PB_USER" >/dev/null 2>&1 ||
  useradd --system --gid "$PB_GROUP" --home-dir "$PB_DATA_DIR" --shell /usr/sbin/nologin --no-create-home "$PB_USER"

install -d -m 0755 -o root -g root "$PB_ROOT" "$PB_ROOT/releases" "$PB_ROOT/env" "$PB_MIGRATIONS_DIR" "$PB_HOOKS_DIR"
install -d -m 0750 -o "$PB_USER" -g "$PB_GROUP" "$PB_DATA_DIR"
# 快照必须落在 pb_data **外面**：rollback.sh 会整目录替换 pb_data，
# 快照放在里面会被自己回滚掉。
install -d -m 0750 -o root -g "$PB_GROUP" "$PB_BACKUP_DIR/pre-deploy" "$PB_BACKUP_DIR/api"
chown "$PB_USER:$PB_GROUP" "$PB_DATA_DIR"

log "取 PocketBase $PB_VERSION 归档"
release_dir=$PB_ROOT/releases/$PB_VERSION
if [ -x "$release_dir/pocketbase" ]; then
  log "  已存在 $release_dir/pocketbase，跳过下载（换版本请改 versions.env）"
else
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  if [ -n "$PB_ARCHIVE_PATH" ]; then
    [ -r "$PB_ARCHIVE_PATH" ] || die "PB_ARCHIVE_PATH 读不到：$PB_ARCHIVE_PATH"
    src=$PB_ARCHIVE_PATH
  else
    src=$tmp/$PB_ARCHIVE
    curl -fsSL --retry 3 --connect-timeout 15 -o "$src" "$PB_DOWNLOAD_URL"
  fi
  printf '%s  %s\n' "$PB_SHA256_LINUX_AMD64" "$src" | sha256sum -c - \
    || die "SHA-256 与 versions.env 不符——包可能被替换，或上游重新打过 release。停手，先人工核对。"

  install -d -m 0755 "$release_dir"
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "$src" -d "$release_dir"
  elif command -v bsdtar >/dev/null 2>&1; then
    bsdtar -xf "$src" -C "$release_dir"
  else
    die "解 zip 需要 unzip 或 bsdtar，两个都没有。装一个需要你确认（dnf install unzip）"
  fi
  [ -f "$release_dir/pocketbase" ] || die "解压后没找到 pocketbase 可执行文件"
  # 二进制归 root 所有、服务用户只读：服务自己不能换掉自己的可执行文件
  chmod 0755 "$release_dir/pocketbase"
  chown -R root:root "$release_dir"
  ln -sfn "$release_dir" "$PB_ROOT/current"
  log "  $("$release_dir/pocketbase" --version 2>&1 | head -1)"
fi

[ -d "$PB_MIGRATIONS_DIR" ] && [ -n "$(ls -A "$PB_MIGRATIONS_DIR" 2>/dev/null)" ] ||
  warn "$PB_MIGRATIONS_DIR 是空的——先跑工作机侧的 deploy/sync-to-host.sh 把迁移同步过来"

log "渲染运行时参数与 systemd unit"
export PB_VERSION PB_ROOT PB_DATA_DIR PB_MIGRATIONS_DIR PB_BACKUP_DIR PB_USER PB_GROUP \
  PB_HTTP PB_SERVICE PB_BACKUP_KEEP PB_BIN PB_ENCRYPTION_ENV PB_HOOKS_DIR
PB_HTTP_PORT=${PB_HTTP##*:}
export PB_HTTP_PORT
PB_SERVE_ARGS="--dir=$PB_DATA_DIR --migrationsDir=$PB_MIGRATIONS_DIR --hooksDir=$PB_HOOKS_DIR --http=$PB_HTTP --automigrate=false"
if [ -n "${PB_ENCRYPTION_ENV:-}" ]; then
  PB_SERVE_ARGS="$PB_SERVE_ARGS --encryptionEnv=$PB_ENCRYPTION_ENV"
fi
export PB_SERVE_ARGS
PB_RENDER_KEYS='PB_VERSION PB_ROOT PB_DATA_DIR PB_MIGRATIONS_DIR PB_BACKUP_DIR PB_USER PB_GROUP
  PB_HTTP PB_HTTP_PORT PB_SERVICE PB_BIN PB_SERVE_ARGS PB_BACKUP_KEEP PB_ENCRYPTION_ENV PB_HOOKS_DIR'

render "$HERE/env/pocketbase.env.in" "$PB_ROOT/env/pocketbase.env.tmp"
install -m 0640 -o root -g "$PB_GROUP" "$PB_ROOT/env/pocketbase.env.tmp" "$PB_ROOT/env/pocketbase.env"
rm -f "$PB_ROOT/env/pocketbase.env.tmp"

render "$HERE/systemd/pocketbase.service.in" "/etc/systemd/system/$PB_SERVICE.service.tmp"
install -m 0644 -o root -g root "/etc/systemd/system/$PB_SERVICE.service.tmp" \
  "/etc/systemd/system/$PB_SERVICE.service"
rm -f "/etc/systemd/system/$PB_SERVICE.service.tmp"

systemctl daemon-reload
systemctl enable "$PB_SERVICE" >/dev/null 2>&1

if [ -n "$ADMIN_EMAIL" ]; then
  log "创建超管 $ADMIN_EMAIL（口令只从终端读，不进 argv 之外的地方；服务此时未启动，避免双写）"
  systemctl stop "$PB_SERVICE" 2>/dev/null || true
  read -rs -p "  超管口令（≥12 位，输入不回显）: " PB_ADMIN_PASS
  echo
  [ ${#PB_ADMIN_PASS} -ge 12 ] || die "口令少于 12 位，PocketBase 会拒绝"
  # 用 create 而不是 upsert：upsert 会把已有超管的口令静默重置掉
  PB_ADMIN_PASS="$PB_ADMIN_PASS" "$PB_BIN" superuser create "$ADMIN_EMAIL" "$PB_ADMIN_PASS" \
    --dir="$PB_DATA_DIR" --migrationsDir="$PB_MIGRATIONS_DIR" 2>&1 | grep -v '^$' ||
    warn "创建超管返回非 0——如果它本来就存在，这条可以忽略"
  unset PB_ADMIN_PASS
  chown_data   # 同上：root 跑 CLI 建的文件要归还给服务账号，否则起服务后写不进去
fi

cat <<EOF

install 完成。下一步（顺序别换）：
  1) sudo bash $HERE/preflight.sh          # 只读体检
  2) sudo bash $HERE/deploy.sh             # 备份 → migrate up → 启动 → 验收
服务尚未启动（unit 只 enable 了）。手工起：systemctl start $PB_SERVICE
EOF
