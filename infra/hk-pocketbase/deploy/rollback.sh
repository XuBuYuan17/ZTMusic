#!/usr/bin/env bash
# 用 backup.sh 的快照把数据目录还原回去。
#
# 这里**从不调用 `migrate down`**：1797900003 是有损定稿（v1 的按源策略记录被丢弃、字段改名+改类型），
# 在有数据的库上 down 会把库打进一个回不去的中间态。回滚的语义是「把文件换回去」，不是「把迁移倒着跑」。
#
#   rollback.sh                      # 列出可用快照
#   rollback.sh <快照目录> --yes      # 还原（会先给当前状态留一份 safety 快照）
#   rollback.sh <快照目录> --yes --binary  # 连 current 符号链接一起退回快照记录的那个二进制
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

load_env

snap=${1:-}
[ $# -gt 0 ] && shift || true
ASSUME_YES=0
FLIP_BINARY=0
for a in "$@"; do
  case "$a" in
    --yes) ASSUME_YES=1 ;;
    --binary) FLIP_BINARY=1 ;;
    *) die "未知参数：$a" ;;
  esac
done

if [ -z "$snap" ]; then
  log "可用快照（$PB_BACKUP_DIR/*/<时间戳>）："
  ls -1dt "$PB_BACKUP_DIR"/*/*/ 2>/dev/null | head -15 || echo "  （一个都没有）"
  [ -e "$PB_BACKUP_DIR/latest" ] && echo "latest -> $(readlink -f "$PB_BACKUP_DIR/latest")"
  exit 0
fi

snap=$(readlink -f "$snap")
[ -r "$snap/meta.txt" ] || die "$snap 不是 backup.sh 产出的快照（缺 meta.txt）"
[ "$ASSUME_YES" -eq 1 ] || die "这是覆盖性操作。确认后加 --yes 再来一次"
require_root

kind=$(sed -n 's/^kind=//p' "$snap/meta.txt")
snap_bin=$(sed -n 's/^pb_bin=//p' "$snap/meta.txt")
case "$kind" in
  api) [ -r "$snap/pb-backup.zip" ] || die "$snap 标的是 api 快照，但没有 pb-backup.zip" ;;
  cold) [ -r "$snap/cold.tar.gz" ] || die "$snap 标的是 cold 快照，但没有 cold.tar.gz" ;;
  *) die "未知快照类型：$kind" ;;
esac
( cd "$snap" && sha256sum -c --status --ignore-missing sha256sums.txt ) ||
  warn "快照校验和没匹配上——继续，但你得知道自己是在恢复哪一份"

log "先给当前状态留一份 safety 快照"
"$HERE/backup.sh" --label safety >/tmp/pb-safety.txt || die "safety 快照失败，停手（不能在没有退路的情况下还原）"
safety=$(sed -n 's/^SNAPSHOT_DIR=//p' /tmp/pb-safety.txt | tail -1)
log "  safety=$safety"

stage=$(mktemp -d /var/tmp/pb-restore.XXXXXX)
trap 'rm -rf "$stage"' EXIT
case "$kind" in
  api)
    if command -v unzip >/dev/null 2>&1; then
      unzip -q -o "$snap/pb-backup.zip" -d "$stage"
    else
      need bsdtar
      bsdtar -xf "$snap/pb-backup.zip" -C "$stage"
    fi
    # 实测 zip 里就三样：data.db / auxiliary.db / types.d.ts
    for f in data.db auxiliary.db; do
      [ -r "$stage/$f" ] || die "快照里没有 $f"
    done
    ;;
  cold) tar -xzf "$snap/cold.tar.gz" -C "$stage" ;;
esac
stage_data=$stage
[ -d "$stage/$(basename "$PB_DATA_DIR")" ] && stage_data="$stage/$(basename "$PB_DATA_DIR")"

systemctl stop "$PB_SERVICE" 2>/dev/null || true

# pb_data/backups 是 PB 快照的存放处，也在 pb_data 里面——还原时得保住它
keep="$stage/_keep_backups"
if [ -d "$PB_DATA_DIR/backups" ]; then
  install -d -m 0750 -o "$PB_USER" -g "$PB_GROUP" "$keep"
  cp -a "$PB_DATA_DIR/backups/." "$keep/"
fi

log "还原 $PB_DATA_DIR（kind=$kind, 源=$snap）"
find "$PB_DATA_DIR" -mindepth 1 -maxdepth 1 -not -name backups -exec rm -rf {} +
if [ "$kind" = api ]; then
  cp -a "$stage/data.db" "$stage/auxiliary.db" "$PB_DATA_DIR/"
  [ -r "$stage/types.d.ts" ] && cp -a "$stage/types.d.ts" "$PB_DATA_DIR/"
else
  find "$stage_data" -mindepth 1 -maxdepth 1 -not -name backups -exec cp -a {} "$PB_DATA_DIR/" \;
fi
[ -d "$keep" ] && { install -d -m 0750 "$PB_DATA_DIR/backups"; cp -a "$keep/." "$PB_DATA_DIR/backups/"; }
chown -R "$PB_USER:$PB_GROUP" "$PB_DATA_DIR"
find "$PB_DATA_DIR" -type d -exec chmod 0750 {} \;
find "$PB_DATA_DIR" -type f -exec chmod 0640 {} \;

if [ "$FLIP_BINARY" -eq 1 ] && [ -n "$snap_bin" ] && [ -x "$snap_bin" ]; then
  ln -sfn "$(dirname "$snap_bin")" "$PB_ROOT/current"
  log "二进制退回 $(readlink -f "$PB_ROOT/current")"
fi

systemctl start "$PB_SERVICE"
port=$(pb_http_port)
if wait_health "http://127.0.0.1:$port/api/health" 30; then
  log "回滚完成，/api/health 已恢复 200"
  echo "  还原自：$snap"
  echo "  还原前的状态在：$safety（要退回这一步：$0 $safety --yes）"
else
  systemctl --no-pager -n 40 status "$PB_SERVICE" >&2 || true
  die "服务起来了但 /api/health 没通——别撤，先看 journalctl -u $PB_SERVICE -n 100"
fi
