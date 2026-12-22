#!/usr/bin/env bash
# 批量发放一次性邀请码，明文打印——这些串就是要交给别人用来注册的，不是机密存储。
#
#   sudo bash /opt/pocketbase/repo/deploy/issue-invites.sh 5
#   sudo bash /opt/pocketbase/repo/deploy/issue-invites.sh 3 --note "给小明"
#
# 码的形态必须匹配 invite_codes.code 的 pattern（^[A-Za-z0-9-]{6,64}$），改格式要连着改迁移。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

load_env
[ -r "$PB_ROOT/env/backup.env" ] || die "需要 $PB_ROOT/env/backup.env（超管凭据）"
# shellcheck disable=SC1091
{ set -a; . "$PB_ROOT/env/backup.env"; set +a; }
need curl

COUNT=${1:-1}
case "$COUNT" in
  '' | *[!0-9]*) die "第一个参数要是数字，例如 $0 5" ;;
esac
shift || true
NOTE=""
[ "${1:-}" = "--note" ] && NOTE=${2:-}

base=http://127.0.0.1:$(pb_http_port)
token=$(curl -fsS --max-time 10 -X POST "$base/api/collections/_superusers/auth-with-password" \
  -H 'Content-Type: application/json' \
  -d "{\"identity\":\"$PB_ADMIN_EMAIL\",\"password\":\"$PB_ADMIN_PASS\"}" |
  sed -n 's/.*"token":"\([^"]*\)".*/\1/p') || token=""
[ -n "$token" ] || die "超管登录失败（服务在跑吗？backup.env 对不对？）"

issued=0
for _ in $(seq 1 "$COUNT"); do
  code="IN-$(openssl rand -hex 6 | tr 'a-f' 'A-F')"
  [ -n "$NOTE" ] || NOTE=""
  body=$(printf '{"code":"%s","note":"%s"}' "$code" "$NOTE")
  status=$(curl -s -o /tmp/invite-issue.json -w '%{http_code}' -X POST -H "Authorization: $token" \
    -H 'Content-Type: application/json' -d "$body" "$base/api/collections/invite_codes/records") || status=000
  if [ "$status" = "200" ] || [ "$status" = "204" ]; then
    printf '%s\n' "$code"
    issued=$((issued + 1))
  else
    warn "发码失败 HTTP $status：$(head -c 160 /tmp/invite-issue.json)"
  fi
done

echo "—— 已发放 $issued/$COUNT 个；每个只能注册一个账号，重复使用会被钩子拒（400）"
echo "   查已用/未用：GET $base/api/collections/invite_codes/records（需超管 token，集合本身对普通用户不可见）"
