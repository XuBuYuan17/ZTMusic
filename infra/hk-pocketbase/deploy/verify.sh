#!/usr/bin/env bash
# 外网侧验收（在**工作机**上跑，打的是 https，不是回环）。
# 口令一律从环境读：PB_ADMIN_EMAIL / PB_ADMIN_PASS，脚本里不出现任何真实凭据。
#
#   PB_DOMAIN=sync.xubuyuan.top bash infra/hk-pocketbase/deploy/verify.sh
#   PB_DOMAIN=... PB_ADMIN_EMAIL=... PB_ADMIN_PASS=... \
#     bash .../verify.sh --smoke      # 顺带跑 24 项冒烟 + 18 项双设备收敛
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

DOMAIN=${PB_DOMAIN:-sync.xubuyuan.top}
RUN_SMOKE=0
[ "${1:-}" = "--smoke" ] && RUN_SMOKE=1
[ $# -gt 0 ] && [ "$RUN_SMOKE" -eq 0 ] && { echo "未知参数：$1（可用 --smoke）" >&2; exit 2; }

fails=0
check() { # check <期望> <实际> <说明>
  if [ "$2" = "$1" ]; then printf '  PASS  %-42s %s\n' "$3" "$2"
  else printf '  FAIL  %-42s %s（期望 %s）\n' "$3" "$2" "$1"; fails=$((fails + 1)); fi
}

echo "== TLS（$DOMAIN:443）=="
cert=$(echo | timeout 10 openssl s_client -servername "$DOMAIN" -connect "$DOMAIN:443" 2>/dev/null |
  openssl x509 -noout -subject -issuer -enddate 2>/dev/null | tr '\n' ' ')
[ -n "$cert" ] && printf '  %s\n' "$cert" || { echo "  FAIL  拿不到证书"; fails=$((fails + 1)); }

echo "== HTTP 层 =="
check 301 "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 "http://$DOMAIN/api/health")" \
  "http 跳转 301"
health=$(curl -sS --max-time 15 "https://$DOMAIN/api/health" || true)
printf '%s\n' "$health" | grep -q '"code":200' && echo "  PASS  /api/health 经反代返回 200" ||
  { echo "  FAIL  /api/health：$health"; fails=$((fails + 1)); }
check 404 "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 "https://$DOMAIN/_/")" \
  "后台 /_/ 默认不暴露"
# 401 还是 403 取决于 PB 的鉴权阶段，本轮没重新实测（本机探测被工具拦了），
# 所以只断言「一定要被拒」——真正的危险信号是它返回 200。
denied() { # denied <实际码> <说明>
  case "$1" in
    401 | 403 | 404) printf '  PASS  %-42s %s\n' "$2" "$1" ;;
    *) printf '  FAIL  %-42s %s（期望被拒 401/403）\n' "$2" "$1"; fails=$((fails + 1)) ;;
  esac
}
denied "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 "https://$DOMAIN/api/collections")" \
  "匿名读集合定义被拒"
denied "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 15 \
  "https://$DOMAIN/api/collections/favorites/records?filter=%28bad%20expr")" \
  "坏 filter 表达式没被静默放过"

echo "== 协议不变式 =="
if [ "$RUN_SMOKE" -eq 1 ]; then
  : "${PB_ADMIN_EMAIL:?--smoke 需要 PB_ADMIN_EMAIL}"
  : "${PB_ADMIN_PASS:?--smoke 需要 PB_ADMIN_PASS}"
  need node
  repo=$(cd "$HERE/../../.." && pwd)
  echo "  --- smoke.mjs ---"
  if PB_URL="https://$DOMAIN" ZT_SMOKE_ALLOW_REMOTE=1 \
    PB_SUPERUSER_EMAIL="$PB_ADMIN_EMAIL" PB_SUPERUSER_PASS="$PB_ADMIN_PASS" \
    node "$repo/infra/hk-pocketbase/tests/smoke.mjs"; then
    echo "  PASS  冒烟"
  else
    echo "  FAIL  冒烟"; fails=$((fails + 1))
  fi
  echo "  --- dual-device.mjs（7 场景收敛）---"
  if PB_URL="https://$DOMAIN" ZT_SMOKE_ALLOW_REMOTE=1 \
    PB_SUPERUSER_EMAIL="$PB_ADMIN_EMAIL" PB_SUPERUSER_PASS="$PB_ADMIN_PASS" \
    node "$repo/infra/hk-pocketbase/tests/dual-device.mjs"; then
    echo "  PASS  双设备"
  else
    echo "  FAIL  双设备"; fails=$((fails + 1))
  fi
  echo "  注：两个脚本只创建 __zt_smoke_* 前缀的临时账号与数据并在结尾删除，不动既有业务数据。"
else
  echo "  SKIPPED  加 --smoke 才跑（需要超管凭据，且会在目标实例建临时账号）"
fi

echo
[ "$fails" -eq 0 ] && { echo "验收通过"; exit 0; }
echo "验收未过：$fails 项 FAIL"
exit 1
