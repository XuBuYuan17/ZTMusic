#!/usr/bin/env bash
# 把 PocketBase 的 location 模板装进 **1Panel 已有的站点**，然后 openresty -t 通过才 reload。
#
# 设计取舍：conf.d 归 1Panel 管（它会重新生成），证书也由 1Panel 的 DNS-01 续期，
# 所以我们只写 sites/<site>/proxy/*.conf —— 那是 1Panel 自己 include 进来的目录，
# 不碰 conf.d 就不会在 1Panel 重建站点配置时互相覆盖。
#
#   sudo bash /opt/pocketbase/repo/deploy/openresty/install-proxy.sh              # 干跑，打印渲染结果
#   sudo PB_DOMAIN=sync.xubuyuan.top bash ... --yes                              # 落地 + reload
#   sudo bash ... --yes --standalone                                             # 手工整站（不经 1Panel 建站，兜底）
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
PB_SITE_DIR_NGINX="/www/sites/$PB_SITE"        # 容器里看到的路径（${WEBSITE_DIR}:/www）
PB_UPSTREAM_URL="http://127.0.0.1:$(pb_http_port)"
# 必须是单行：render() 用 sed 做替换，值里有换行或 & 会写坏文件
PB_ADMIN_PATH_POLICY=${PB_ADMIN_PATH_POLICY:-'    location ^~ /_/ { return 404; }'}
STANDALONE=0
APPLY=0
for a in "${@:-}"; do
  case "$a" in
    --yes) APPLY=1 ;;
    --standalone) STANDALONE=1 ;;
    *) die "未知参数：$a" ;;
  esac
done

export PB_SITE PB_DOMAIN PB_WEBSITE_DIR PB_SITE_DIR PB_SITE_DIR_NGINX PB_UPSTREAM_URL PB_ADMIN_PATH_POLICY
PB_RENDER_KEYS='PB_SITE PB_DOMAIN PB_WEBSITE_DIR PB_SITE_DIR PB_SITE_DIR_NGINX PB_UPSTREAM_URL PB_ADMIN_PATH_POLICY'
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
render "$HERE/openresty/proxy.conf.in" "$out/proxy.conf"
render "$HERE/openresty/site.conf.in" "$out/site.conf"

echo "upstream = $PB_UPSTREAM_URL"
echo "site     = $PB_SITE_DIR  (容器内 $PB_SITE_DIR_NGINX)"
echo "--- proxy.conf（渲染后）---"
cat "$out/proxy.conf"
if [ "$STANDALONE" -eq 1 ]; then
  echo "--- site.conf（渲染后，兜底方案才用）---"
  cat "$out/site.conf"
fi
if [ "$APPLY" -eq 0 ]; then
  echo
  echo "干跑结束（什么都没改）。要落地：$0 --yes"
  exit 0
fi

cname=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -i openresty | head -1)
[ -n "$cname" ] || die "找不到 openresty 容器，没有 -t 门禁就 reload 等于裸奔"

if [ "$STANDALONE" -eq 0 ]; then
  [ -d "$PB_SITE_DIR" ] || die "$PB_SITE_DIR 不存在——先在 1Panel 建好站点 $PB_SITE（含证书），再跑本脚本"
  [ -r "$PB_SITE_DIR/ssl/fullchain.pem" ] && [ -r "$PB_SITE_DIR/ssl/privkey.pem" ] ||
    die "$PB_SITE 还没有证书。1Panel 里签一枚（DNS-01，自动续期在用）；/root/.acme.sh 那个 cron 在这台机上是空转的，别按它判断"
  install -d -m 0755 "$PB_SITE_DIR/proxy"
  ts=$(date -u +%Y%m%dT%H%M%SZ)
  # 同目录里已有的 `location ^~ /`（1Panel 默认 proxy/root.conf）必须让位，否则 duplicate location
  for f in "$PB_SITE_DIR"/proxy/*.conf; do
    [ -e "$f" ] || continue
    if grep -q 'location \^~ /' "$f"; then
      mv -f "$f" "$f.disabled-$ts"
      echo "  让位：$f -> $f.disabled-$ts"
    fi
  done
  [ -e "$PB_SITE_DIR/proxy/pocketbase.conf" ] &&
    cp -p "$PB_SITE_DIR/proxy/pocketbase.conf" "$PB_SITE_DIR/proxy/pocketbase.conf.bak-$ts"
  install -m 0644 -o root -g root "$out/proxy.conf" "$PB_SITE_DIR/proxy/pocketbase.conf"
  target="$PB_SITE_DIR/proxy/pocketbase.conf"
else
  ts=$(date -u +%Y%m%dT%H%M%SZ)
  [ -e "$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf" ] &&
    cp -p "$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf" "$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf.bak-$ts"
  install -d -m 0755 "$PB_SITE_DIR"/{log,proxy}
  install -m 0644 -o root -g root "$out/proxy.conf" "$PB_SITE_DIR/proxy/pocketbase.conf"
  install -m 0644 -o root -g root "$out/site.conf" "$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf"
  target="$PB_WEBSITE_DIR/conf.d/$PB_SITE.conf"
fi

if ! docker exec "$cname" /usr/local/openresty/bin/openresty -t 2>&1 | tail -3; then
  die "openresty -t 不通过，未 reload。回滚：把刚写入的文件换成同目录下的 .bak/.disabled 版本再 -t"
fi
docker exec "$cname" /usr/local/openresty/bin/openresty -s reload
echo "已 reload。落地文件：$target"
echo "自证：curl -sSo /dev/null -w '%{http_code}\\n' https://$PB_DOMAIN/api/health   # 期望 200"
