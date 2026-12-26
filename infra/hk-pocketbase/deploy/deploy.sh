#!/usr/bin/env bash
# 一次受控发布：备份 → 停服务 → migrate up → 起服务 → 验收；任何一步失败自动回到刚才的快照。
# 幂等：没有新迁移时 `migrate up` 不产生任何变更，重跑安全。
#
#   sudo bash /opt/pocketbase/repo/deploy/deploy.sh
#   sudo bash /opt/pocketbase/repo/deploy/deploy.sh --repo /opt/pocketbase/repo   # 顺带同步迁移目录
#   sudo bash /opt/pocketbase/repo/deploy/deploy.sh --with-auto-backup           # 打开 PB 自带的 cron 备份
#
# 红线：不提供「跳过备份」的开关。远端变更前必须整库快照并记下回滚点。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

require_linux
require_root
load_env

REPO_DIR=""
WITH_AUTO_BACKUP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO_DIR=${2:-}; shift 2 ;;
    --with-auto-backup) WITH_AUTO_BACKUP=1; shift ;;
    *) die "未知参数：$1" ;;
  esac
done

need curl
need systemctl
need sha256sum

EXPECTED_COLLECTIONS="favorites playlists playlist_tracks lyric_match_prefs account_prefs user_secrets invite_codes"
port=$(pb_http_port)
base=http://127.0.0.1:$port

if [ -n "$REPO_DIR" ]; then
  [ -d "$REPO_DIR/pb_migrations" ] || die "$REPO_DIR 下面没有 pb_migrations"
  log "同步迁移文件 $REPO_DIR/pb_migrations → $PB_MIGRATIONS_DIR"
  # 只增不改不删：迁移文件一旦上过线就永远保留，删它会让 _migrations 历史对不上
  cp -an "$REPO_DIR/pb_migrations/." "$PB_MIGRATIONS_DIR/" 2>/dev/null ||
    cp -p "$REPO_DIR/pb_migrations"/*.js "$PB_MIGRATIONS_DIR"/
  ls -l "$PB_MIGRATIONS_DIR"
  # 钩子是邀请码的执行方：只同步迁移不同步钩子，schema 说要码但没人拦，等于注册全开
  if [ -d "$REPO_DIR/pb_hooks" ]; then
    log "同步钩子 $REPO_DIR/pb_hooks → $PB_HOOKS_DIR"
    cp -p "$REPO_DIR/pb_hooks"/*.js "$PB_HOOKS_DIR"/ 2>/dev/null || warn "$REPO_DIR/pb_hooks 里没有 .js 文件"
  fi
fi

log "1/5 整库快照"
snap=$("$HERE/backup.sh" --label pre-deploy | sed -n 's/^SNAPSHOT_DIR=//p' | tail -1) ||
  die "整库快照失败——没有回滚点就不动库（这是红线，不要用 --force 绕）"
[ -n "$snap" ] && [ -d "$snap" ] || die "backup.sh 没给出快照目录"
log "   回滚点：$snap"

log "2/5 停服务（迁移期间只允许一个写库进程）"
systemctl stop "$PB_SERVICE"

log "3/5 migrate up"
if ! pb migrate up 2>&1 | tee /tmp/pb-migrate.$$.log; then
  warn "迁移失败，自动回滚到 $snap"
  "$HERE/rollback.sh" "$snap" --yes
  die "已回到迁移前的状态；失败输出留在 /tmp/pb-migrate.$$.log"
fi
applied=$(grep -c '^Applied ' /tmp/pb-migrate.$$.log || true)
log "   本次实际应用 $applied 个迁移"
# 上面这条 CLI 是 root 跑的，新建/改动的库文件会归 root，服务账号就写不进去了
chown_data

log "4/5 起服务"
started_at=$(date '+%Y-%m-%d %H:%M:%S')
systemctl start "$PB_SERVICE"
if ! wait_health "$base/api/health" 30; then
  warn "health 不通，自动回滚"
  systemctl --no-pager -n 30 status "$PB_SERVICE" 2>&1 | tail -20 || true
  "$HERE/rollback.sh" "$snap" --yes
  die "已回滚"
fi

log "5/5 验收"
curl -sS "$base/api/health"; echo
# 光看 health 不够：它是只读接口。2026-12-22 在 hk 上，数据目录被 root 占有时 /api/health 照样 200，
# 而每一次写入都在报 `attempt to write a readonly database (8)`，直到 harden 保存设置才暴露。
ro=$(journalctl -u "$PB_SERVICE" --since "$started_at" --no-pager 2>/dev/null | grep -ci 'readonly database') || ro=0
[ "${ro:-0}" -eq 0 ] || die "启动后有 $ro 条 readonly database —— 数据目录属主/权限不对（多半是 root 跑 CLI 留下的）。手工修：chown -R $PB_USER:$PB_GROUP $PB_DATA_DIR && systemctl restart $PB_SERVICE"
log "   写路径干净（journal 无 readonly database）"
canbackup=$(curl -sS "$base/api/health" | sed -n 's/.*"canBackup":\([a-z]*\).*/\1/p') || canbackup=""
[ -n "$canbackup" ] && log "   canBackup=$canbackup"

if [ -r "$PB_ROOT/env/backup.env" ]; then
  # shellcheck disable=SC1091
  { set -a; . "$PB_ROOT/env/backup.env"; set +a; } || true
  token=$(curl -fsS --max-time 10 -X POST "$base/api/collections/_superusers/auth-with-password" \
    -H 'Content-Type: application/json' \
    -d "{\"identity\":\"${PB_ADMIN_EMAIL:-}\",\"password\":\"${PB_ADMIN_PASS:-}\"}" |
    sed -n 's/.*"token":"\([^"]*\)".*/\1/p' || true)
  if [ -n "$token" ]; then
    present=$(curl -fsS -H "Authorization: $token" "$base/api/collections?perPage=100" |
      grep -o '"name":"[^"]*"' | sed 's/.*:"//;s/"//' | sort | tr '\n' ' ') || present=""
    missing=""
    for c in $EXPECTED_COLLECTIONS; do
      case " $present " in *" $c "*) ;; *) missing="$missing $c" ;; esac
    done
    if [ -n "$missing" ]; then
      die "集合缺失：$missing —— 迁移没生效或被改过，回滚点 $snap"
    fi
    log "   业务集合齐备：$EXPECTED_COLLECTIONS"
    # 有 invite_codes 却没有钩子 = 邀请码只是张空表，注册其实仍然全开，必须当场判失败
    if ! ls "${PB_HOOKS_DIR:-/opt/pocketbase/pb_hooks}"/*.js >/dev/null 2>&1; then
      die "invite_codes 已建但 $PB_HOOKS_DIR 里没有钩子文件——注册不受邀请码约束，先同步 pb_hooks"
    fi
  else
    warn "超管登录失败，跳过集合校验（不影响本次发布结论，但契约检查没做）"
  fi
else
  warn "没有 $PB_ROOT/env/backup.env，跳过集合校验"
fi

if [ "$WITH_AUTO_BACKUP" -eq 1 ]; then
  if [ -n "${token:-}" ]; then
    # 实测：PATCH /api/settings 200，PUT 404；字段名是 cron / cronMaxKeep（不是 maxFiles）
    curl -fsS -o /dev/null -w 'PB cron 备份 -> %{http_code}\n' -X PATCH -H "Authorization: $token" \
      -H 'Content-Type: application/json' \
      -d '{"backups":{"cron":"0 3 * * *","cronMaxKeep":3}}' "$base/api/settings" \
      || warn "cron 备份设置失败（PB 的 cron 快照只会留在 pb_data/backups 里，仍然需要 backup.sh 做脱目录拷贝）"
  else
    warn "--with-auto-backup 需要超管凭据"
  fi
fi

cat <<EOF

发布完成。
  快照/回滚点：$snap
  回滚命令：   sudo bash $HERE/rollback.sh $snap --yes
  看日志：     journalctl -u $PB_SERVICE -f
  外网验收：   工作机上跑 deploy/verify.sh
EOF
