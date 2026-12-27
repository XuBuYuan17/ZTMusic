#!/usr/bin/env bash
# 用 acme.sh 走 HTTP-01 给同步域名签发并安装证书，然后接上反代片段。
#
#   sudo bash /opt/pocketbase/repo/deploy/openresty/issue-cert.sh            # 干跑，只打印将做什么
#   sudo bash /opt/pocketbase/repo/deploy/openresty/issue-cert.sh --yes
#
# 为什么走这条路（2026-12-22 用户裁决）：1Panel 建站点要在面板里手点，证书才能进它的 website_ssls 表
# 并由它的 DNS-01 自动续期。这台机现在没有 sync 站点，所以改用 acme.sh + HTTP-01 自签自续。
# **代价要说清楚**：这台机上从此有两条互不知情的续期通道（1Panel 与 acme.sh）。
# 当年 x 证书差点过期就是这个成因，所以本脚本把三件事固化下来：
#   1) 证书只装到 sites/<site>/ssl/，与 1Panel 的目录约定一致，将来迁回面板不用挪文件；
#   2) --install-cert 带 --reloadcmd，续期后自动 reload，不依赖人记着；
#   3) 收尾强制核对 crontab 里有 acme.sh --cron，并打印到期日——缺 cron 就当场报错而不是"应该没问题"。
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"

require_linux
require_root
load_env

PB_SITE=${PB_SITE:-sync}
PB_DOMAIN=${PB_DOMAIN:-sync.xubuyuan.top}
PB_WEBSITE_DIR=${PB_WEBSITE_DIR:-/opt/1panel/www}
PB_SITE_DIR="$PB_WEBSITE_DIR/sites/$PB_SITE"
PB_SITE_DIR_NGINX="/www/sites/$PB_SITE"
ACME=${ACME_SH:-/root/.acme.sh/acme.sh}
LE_DIR=https://acme-v02.api.letsencrypt.org/directory
CONF="$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf"
APPLY=0
[ "${1:-}" = "--yes" ] && APPLY=1
[ $# -gt 0 ] && [ "$APPLY" -eq 0 ] && die "未知参数：$1（可用 --yes）"

[ -x "$ACME" ] || die "找不到可执行的 $ACME（ACME_SH 可覆盖）"
need docker
cname=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -i openresty | head -1) || cname=""
[ -n "$cname" ] || die "找不到 openresty 容器"

# LE 从 2021 起注册账户必须带邮箱（TOS）。优先用环境变量，否则复用这台机已有的 acme 账户邮箱，
# 绝不擅自填一个"看起来像"的地址进去。
email=${PB_ACME_EMAIL:-}
if [ -z "$email" ] && [ -r /root/.acme.sh/account.conf ]; then
  # 这台机 account.conf 里的值带单引号（ACCOUNT_EMAIL='admin@…'），两种引号都得剥掉，
  # 否则原样传给 --accountemail 会让 LE 的 TOS 校验失败
  email=$(grep -m1 '^ACCOUNT_EMAIL=' /root/.acme.sh/account.conf 2>/dev/null | cut -d= -f2- | tr -d "\"'") || email=""
fi
[ -n "$email" ] || die "需要 ACME 账户邮箱：PB_ACME_EMAIL=you@example.com bash $0 --yes"

echo "域名     : $PB_DOMAIN"
echo "站点目录 : $PB_SITE_DIR（容器内 $PB_SITE_DIR_NGINX）"
echo "conf     : $CONF"
echo "acme     : $ACME  CA=$LE_DIR  账户邮箱=${email%%@*}@…"
echo "反代容器 : $cname"
if [ "$APPLY" -eq 0 ]; then
  echo
  echo "干跑结束。要执行：$0 --yes"
  exit 0
fi

install -d -m 0755 "$PB_SITE_DIR"/{index,log,proxy,ssl}
ts=$(date -u +%Y%m%dT%H%M%SZ)
[ -e "$CONF" ] && cp -p "$CONF" "$CONF.bak-$ts" && echo "  既有 conf 备份：$CONF.bak-$ts"

export PB_SITE PB_DOMAIN PB_WEBSITE_DIR PB_SITE_DIR PB_SITE_DIR_NGINX
PB_RENDER_KEYS='PB_SITE PB_DOMAIN PB_WEBSITE_DIR PB_SITE_DIR PB_SITE_DIR_NGINX'
render "$HERE/openresty/acme-bootstrap.conf.in" "$CONF.tmp"
mv "$CONF.tmp" "$CONF"

if ! docker exec "$cname" /usr/local/openresty/bin/openresty -t 2>&1 | tail -2; then
  [ -e "$CONF.bak-$ts" ] && mv -f "$CONF.bak-$ts" "$CONF" || rm -f "$CONF"
  docker exec "$cname" /usr/local/openresty/bin/openresty -s reload
  die "bootstrap conf 语法不过，已回滚，未签发"
fi
docker exec "$cname" /usr/local/openresty/bin/openresty -s reload
echo "  HTTP-01 入口已就位"

echo "=== 签发 ==="
"$ACME" --issue --server "$LE_DIR" --accountemail "$email" \
  -d "$PB_DOMAIN" -w "$PB_SITE_DIR/index" --keylength ec-256 2>&1 | tail -6

echo "=== 安装证书 + 续期后自动 reload ==="
"$ACME" --install-cert -d "$PB_DOMAIN" --keylength ec-256 \
  --key-file "$PB_SITE_DIR/ssl/privkey.pem" \
  --fullchain-file "$PB_SITE_DIR/ssl/fullchain.pem" \
  --reloadcmd "docker exec $cname /usr/local/openresty/bin/openresty -s reload" 2>&1 | tail -4
chmod 600 "$PB_SITE_DIR/ssl/privkey.pem"

echo "=== 换成整站 HTTPS + 反代片段 ==="
# install-proxy.sh 与本脚本同在 openresty/ 下，而 $HERE 是上一层 deploy/（模板路径要按它算）
bash "$HERE/openresty/install-proxy.sh" --standalone --yes

echo "=== 收尾自检 ==="
openssl x509 -noout -subject -issuer -enddate -in "$PB_SITE_DIR/ssl/fullchain.pem"
if crontab -l 2>/dev/null | grep -q 'acme.sh --cron'; then
  echo "  PASS 续期 cron 在位：$(crontab -l | grep 'acme.sh --cron' | head -1)"
else
  echo "  FAIL 没有 acme.sh --cron 的 cron —— 证书会在 90 天后过期，现在补："
  echo "       (crontab -l 2>/dev/null; echo '27 4 * * * \$HOME/.acme.sh/acme.sh --cron --home \$HOME/.acme.sh > /dev/null') | crontab -"
  exit 1
fi
echo "  外网侧接着跑：PB_DOMAIN=$PB_DOMAIN bash infra/hk-pocketbase/deploy/verify.sh"
