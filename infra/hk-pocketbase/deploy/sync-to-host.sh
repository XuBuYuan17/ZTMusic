#!/usr/bin/env bash
# 在**工作机**（Windows / Git Bash）上跑：把这套东西推到 hk 的 /opt/pocketbase/repo。
# 只增不删——迁移文件上线后永远留在机器上，否则 _migrations 历史会和目录对不上。
#
#   bash infra/hk-pocketbase/deploy/sync-to-host.sh            # 干跑，只列清单和校验和
#   bash infra/hk-pocketbase/deploy/sync-to-host.sh --apply     # 真推
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/.." && pwd)        # infra/hk-pocketbase
HOST=${PB_SSH_HOST:-hk}
REMOTE_DIR=${PB_REMOTE_REPO:-/opt/pocketbase/repo}
PUSH=(pb_migrations deploy tests README.md)
APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
[ $# -gt 0 ] && [ "$APPLY" -eq 0 ] && { echo "未知参数：$1（可用 --apply）" >&2; exit 2; }

for f in "${PUSH[@]}"; do
  [ -e "$SRC/$f" ] || { echo "FATAL: 待推内容缺失 $SRC/$f" >&2; exit 1; }
done

echo "本地源：$SRC"
echo "目标：  $HOST:$REMOTE_DIR（不删除远端已有文件）"
echo "--- 文件清单 ---"
(cd "$SRC" && tar -cf /tmp/zt-pb-push.tar "${PUSH[@]}")
tar -tf /tmp/zt-pb-push.tar | sed 's/^/  /'
sum=$(sha256sum /tmp/zt-pb-push.tar | cut -d' ' -f1)
echo "归档 SHA-256：$sum   ($(wc -c </tmp/zt-pb-push.tar) bytes)"

if [ "$APPLY" -eq 0 ]; then
  echo
  echo "干跑结束。要真推：$0 --apply"
  exit 0
fi

ssh -o BatchMode=yes -o ConnectTimeout=12 "$HOST" \
  "install -d -m 0755 $REMOTE_DIR && tar -C $REMOTE_DIR -xf - && ls -l $REMOTE_DIR" < /tmp/zt-pb-push.tar
echo
echo "推送完成。远端接着跑："
echo "  sudo bash $REMOTE_DIR/deploy/preflight.sh"
echo "  sudo bash $REMOTE_DIR/deploy/install.sh"
echo "  sudo bash $REMOTE_DIR/deploy/deploy.sh"
