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
PUSH=(pb_migrations pb_hooks deploy tests README.md)
APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
[ $# -gt 0 ] && [ "$APPLY" -eq 0 ] && { echo "未知参数：$1（可用 --apply）" >&2; exit 2; }

for f in "${PUSH[@]}"; do
  [ -e "$SRC/$f" ] || { echo "FATAL: 待推内容缺失 $SRC/$f" >&2; exit 1; }
done

# 换行门禁：CRLF 的 shell 脚本推上去只会得到 `$'\r': command not found`，等目标机报错就晚了。
# .gitattributes 已经强制 LF，这条是最后一道（手改、绕过 git 时兜底）。
#
# 检测必须按字节数 CR，不能用 grep '$\r' 或 awk /\r/：前者在 MSYS 下 CR 进 argv 会被吞成空模式
# （纯 LF 文件也全行命中），后者 gawk 文本模式先把行尾 CR 吃掉（真 CRLF 文件反而报无）。
# `tr -d -c '\r'` 里的 \r 是 tr 自己的转义，不经过 shell 传参，两种坑都绕开了。
cd "$SRC"
# 只管会被 bash / systemd / nginx 加载的那几类——JS 与 Markdown 带 CRLF 不影响语义，
# 拦它们只会让人把这个门禁当成噪音。
crlf=""
checked=0
while IFS= read -r -d '' f; do
  checked=$((checked + 1))
  [ "$(tr -d -c '\r' <"$f" | wc -c)" = "0" ] || crlf="$crlf
  $f"
done < <(find "${PUSH[@]}" -type f \( -name '*.sh' -o -name '*.in' -o -name '*.env' -o -name '*.conf' \) -print0)
if [ -n "$crlf" ]; then
  echo "FATAL: 下列文件含 CR，到 Linux 上跑不起来（跑 git add --renormalize infra/hk-pocketbase && 重新 checkout）：" >&2
  printf '%s\n' "$crlf" >&2
  exit 1
fi
echo "换行检查：$checked 个待执行文件，0 个含 CR"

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
