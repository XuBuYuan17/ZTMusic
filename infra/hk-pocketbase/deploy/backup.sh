#!/usr/bin/env bash
# 整库快照，落在 pb_data **外面**（$PB_BACKUP_DIR/<label>/<UTC时间戳>/）。
#
#   服务在跑 → 用 PocketBase 自己的备份接口（SQLite 一致性快照）：
#       POST /api/backups        → 204，**客户端传的 key 会被忽略**，
#                                   文件名固定 pb_backup_<appName小写>_<UTC秒>.zip
#       GET  /api/backups        → 200 列表（key/size/modified）
#       GET  /api/backups/<key>  → 403（超管 token 也一样，v0.40.6 实测）
#                                   ⇒ 取件只能读本地文件，本脚本因此是「本机拷贝」而不是「下载」
#   服务没跑 → 冷拷贝数据目录（tar，排除 backups/ 子目录）
#
# 口令只从环境或 /opt/pocketbase/env/backup.env(0600) 读，不出现在仓库、argv 之外的任何地方。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

load_env

LABEL=manual
FORCE_COLD=0
while [ $# -gt 0 ]; do
  case "$1" in
    --label) LABEL=${2:-manual}; shift 2 ;;
    --cold) FORCE_COLD=1; shift ;;
    *) die "未知参数：$1（可用 --label <名> / --cold）" ;;
  esac
done
case "$LABEL" in
  *[!a-zA-Z0-9._-]*) die "--label 只能用字母数字 . _ -" ;;
esac

need curl
need sha256sum
need tar

[ -d "$PB_DATA_DIR" ] || die "数据目录不存在：$PB_DATA_DIR（还没装过？）"

ts=$(date -u +%Y%m%dT%H%M%SZ)
snap="$PB_BACKUP_DIR/$LABEL/$ts"
install -d -m 0750 -o root -g "$PB_GROUP" "$snap"

kind=""
if service_active && [ "$FORCE_COLD" -eq 0 ]; then
  [ -r "$PB_ROOT/env/backup.env" ] && { set -a; . "$PB_ROOT/env/backup.env"; set +a; }
  : "${PB_ADMIN_EMAIL:?服务在跑，走接口备份需要 PB_ADMIN_EMAIL（写进 $PB_ROOT/env/backup.env 并 chmod 600，或加 --cold 做冷拷贝）}"
  : "${PB_ADMIN_PASS:?缺少 PB_ADMIN_PASS}"

  port=$(pb_http_port)
  base=http://127.0.0.1:$port
  token=$(curl -fsS --max-time 10 -X POST "$base/api/collections/_superusers/auth-with-password" \
    -H 'Content-Type: application/json' \
    -d "{\"identity\":\"$PB_ADMIN_EMAIL\",\"password\":\"$PB_ADMIN_PASS\"}" |
    sed -n 's/.*"token":"\([^"]*\)".*/\1/p') || token=""
  [ -n "$token" ] || die "超管登录失败（检查 PB_ADMIN_EMAIL / PB_ADMIN_PASS，或看 $base 是否就是本实例）"

  before=$(ls -1 "$PB_DATA_DIR/backups" 2>/dev/null | sort) || before=""
  code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Authorization: $token" "$base/api/backups") || code=000
  [ "$code" = 204 ] || [ "$code" = 200 ] || die "POST /api/backups 返回 $code（实测成功是 204）"

  newest=""
  for _ in $(seq 1 60); do
    sleep 1
    after=$(ls -1 "$PB_DATA_DIR/backups" 2>/dev/null | sort) || after=""
    newest=$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | tail -1) || newest=""
    [ -n "$newest" ] && break
  done
  [ -n "$newest" ] || die "等了 60s，$PB_DATA_DIR/backups 里没出现新快照"
  install -m 0640 -o root -g "$PB_GROUP" "$PB_DATA_DIR/backups/$newest" "$snap/pb-backup.zip"
  kind=api
  log "接口快照：$newest ($(wc -c <"$snap/pb-backup.zip") bytes)"
else
  # 冷拷贝：pb_data/backups 里是历史快照，不该被塞进新快照里滚雪球
  tar -C "$(dirname "$PB_DATA_DIR")" --exclude="$(basename "$PB_DATA_DIR")/backups" \
    -czf "$snap/cold.tar.gz" "$(basename "$PB_DATA_DIR")"
  kind=cold
  log "冷拷贝：$(wc -c <"$snap/cold.tar.gz") bytes"
fi

# 配置一起存：回滚时代码/单元/参数要能成套还原
cp -p "$PB_ROOT/env/pocketbase.env" "$snap/pocketbase.env" 2>/dev/null || true
cp -p "/etc/systemd/system/$PB_SERVICE.service" "$snap/$PB_SERVICE.service" 2>/dev/null || true
{
  echo "created=$ts"
  echo "kind=$kind"
  echo "label=$LABEL"
  echo "pb_version=${PB_VERSION:-unknown}"
  echo "pb_bin=$(readlink -f "$PB_BIN" 2>/dev/null || echo unknown)"
  echo "data_dir=$PB_DATA_DIR"
  echo "service_state=$(systemctl is-active "$PB_SERVICE" 2>/dev/null || echo unknown)"
  if [ -r "$PB_DATA_DIR/data.db" ]; then db_bytes=$(wc -c <"$PB_DATA_DIR/data.db"); else db_bytes=0; fi
  echo "data_db_bytes=$db_bytes"
  echo "migrations=$(ls -1 "$PB_MIGRATIONS_DIR" 2>/dev/null | tr '\n' ' ')"
  (cd "$snap" && sha256sum pb-backup.zip cold.tar.gz 2>/dev/null) >"$snap/sha256sums.txt" || true
} >"$snap/meta.txt"
chmod 0640 "$snap"/* 2>/dev/null || true
ln -sfn "$snap" "$PB_BACKUP_DIR/latest"

# 只清我们自己的 out-of-tree 拷贝，不动 pb_data/backups（那是 PB 的原生存活地）
if [ "${PB_BACKUP_KEEP:-7}" -gt 0 ] 2>/dev/null; then
  mapfile -t old < <(ls -1dt "$PB_BACKUP_DIR/$LABEL"/*/ 2>/dev/null | tail -n +$((PB_BACKUP_KEEP + 1)))
  for d in "${old[@]:-}"; do [ -n "$d" ] && rm -rf "$d" && log "清理过期快照 ${d}"; done
fi

log "快照就绪：$snap"
printf 'SNAPSHOT_DIR=%s\n' "$snap"
