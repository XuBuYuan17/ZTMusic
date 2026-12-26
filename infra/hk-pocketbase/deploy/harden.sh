#!/usr/bin/env bash
# 把 app settings 收紧到「可以开自助注册」的状态。幂等，可反复跑。
#
#   sudo bash /opt/pocketbase/repo/deploy/harden.sh           # 只读，打印当前值与将要写的值
#   sudo bash /opt/pocketbase/repo/deploy/harden.sh --apply
#
# 字段名与生效性都在本机 v0.40.6 实测过（见 deploy/README.md「自助注册」一节）：
#   - 开关叫 rateLimits.**enabled**，写成 enable 会被**静默忽略**并返回 200（骗人）
#   - 规则形状是 {label, audience, duration, maxRequests}；duration 单位是**秒**
#   - label 只接受 `*:动作` 与路径前缀两种；`POST:/path`、`*`、`*/path` 都是 400
#     （路径前缀虽被接受，但实测对注册 POST 不生效，所以闸门只能挂在 `*:create` 上）
#   - trustedProxy 默认 headers 为空 ⇒ 反代后所有访客会被算成同一个 IP
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

load_env
[ -r "$PB_ROOT/env/backup.env" ] || die "需要 $PB_ROOT/env/backup.env（超管邮箱与口令，0600）"
# shellcheck disable=SC1091
{ set -a; . "$PB_ROOT/env/backup.env"; set +a; }
need curl
need awk   # extract_key 靠它做花括号配对

APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
[ $# -gt 0 ] && [ "$APPLY" -eq 0 ] && die "未知参数：$1（可用 --apply）"

base=http://127.0.0.1:$(pb_http_port)
token=$(curl -fsS --max-time 10 -X POST "$base/api/collections/_superusers/auth-with-password" \
  -H 'Content-Type: application/json' \
  -d "{\"identity\":\"$PB_ADMIN_EMAIL\",\"password\":\"$PB_ADMIN_PASS\"}" |
  sed -n 's/.*"token":"\([^"]*\)".*/\1/p') || token=""
[ -n "$token" ] || die "超管登录失败（确认服务在跑、backup.env 里的凭据对）"

show() {
  local cur
  cur=$(curl -s -H "Authorization: $token" "$base/api/settings")
  printf '  rateLimits: %s\n' "$(extract_key "$cur" rateLimits)"
  printf '  trustedProxy: %s\n' "$(extract_key "$cur" trustedProxy)"
}

echo "=== 当前值 ==="
show

PAYLOAD='{"rateLimits":{"enabled":true,"excludedIPs":[],"rules":[
{"label":"*:auth","audience":"","duration":60,"maxRequests":10},
{"label":"*:create","audience":"","duration":60,"maxRequests":120},
{"label":"/api/batch","audience":"","duration":1,"maxRequests":3},
{"label":"/api/","audience":"","duration":10,"maxRequests":300}]},
"trustedProxy":{"headers":["X-Forwarded-For"],"useLeftmostIP":false}}'

echo "=== 将写入 ==="
printf '%s\n' "$PAYLOAD" | tr -d ' \n' | head -c 400; echo
cat <<'WHY'
  阈值理由：
    *:auth   10/60s —— 正常登录与 auth-refresh 够用；实测把这条压到 2/3s 时 8 次里 6 次 429，说明有效
    *:create 120/60s —— 注意它限的是**所有集合**的 create，一次导入上百条歌单曲目要留余量，不能设太低
    /api/    300/10s —— 保持出厂值
  trustedProxy 必填：openresty 与本服务共用宿主网络栈，不认 X-Forwarded-For 的话所有客户端会被
  合并成一个 127.0.0.1 的桶，限流会误伤正常用户（这条只实测了字段可写与读回，误伤行为未在现网复现）。
WHY

if [ "$APPLY" -eq 0 ]; then
  echo "干跑结束。要落地：$0 --apply"
  exit 0
fi

payload=$(printf '%s' "$PAYLOAD" | tr -d '\n ')
code=$(curl -s -o /tmp/harden.json -w '%{http_code}' -X PATCH -H "Authorization: $token" \
  -H 'Content-Type: application/json' -d "$payload" "$base/api/settings") || code=000
[ "$code" = 200 ] || die "PATCH /api/settings 返回 $code：$(head -c 300 /tmp/harden.json)"
check=$(curl -s -H "Authorization: $token" "$base/api/settings") || check=""
rl=$(extract_key "$check" rateLimits)
tp=$(extract_key "$check" trustedProxy)
printf '%s' "$rl" | grep -q '"enabled":true' || die "读回显示 rateLimits 未启用：$rl"
printf '%s' "$tp" | grep -q 'X-Forwarded-For' || die "读回显示 trustedProxy 没有 X-Forwarded-For：$tp"
[ "$(printf '%s' "$rl" | grep -o '"label"' | wc -l)" = "4" ] || die "读回的规则数不是 4 条：$rl"

echo "=== 写后读回 ==="
show
cat <<EOF

完成。还差两步才算真的敢开注册：
  1) SMTP：没配的话 request-verification 会返回 204 但邮件发不出去（实测），
     届时必须把 users.authRule 保持为 ""（未验证也能登录），陌生人建号就能直接用。
     配好 SMTP 后追加一条迁移把 authRule 改成 "verified = true"——
     实测那样未验证账号登录返回 403，灌水建的号拿不到任何数据。
  2) 客户端侧别忘了：所有 create 必须显式带 user 字段（实测漏了是 400 Failed to create record，
     冒用别人的 user 也是 400），PB 不会自动填 owner。
EOF
