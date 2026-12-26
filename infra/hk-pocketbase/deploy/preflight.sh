#!/usr/bin/env bash
# 只读体检：不改任何东西，只判断「现在适不适合动这台机」。
# 2026-12-22 在 hk 上跑出的事实已经写进 README，这里给的是可重复执行版本。
#
#   sudo bash /opt/pocketbase/repo/deploy/preflight.sh
# 退出码：0 全过 / 1 有 FAIL / 2 只有 WARN
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$HERE/lib.sh"
# shellcheck disable=SC1091
. "$HERE/versions.env"

# 体检要能在 install.sh 之前跑，所以这里全部给默认值，不依赖 /opt/pocketbase/env 已存在
PB_ROOT=${PB_ROOT:-/opt/pocketbase}
PB_DATA_DIR=${PB_DATA_DIR:-/var/lib/pocketbase/pb_data}
PB_MIGRATIONS_DIR=${PB_MIGRATIONS_DIR:-$PB_ROOT/pb_migrations}
PB_HTTP=${PB_HTTP:-127.0.0.1:8090}
PB_USER=${PB_USER:-pocketbase}
PB_SERVICE=${PB_SERVICE:-pocketbase}
PB_SITE=${PB_SITE:-sync}
port=${PB_HTTP##*:}

fails=0
warns=0
ok()   { printf '  PASS  %-26s %s\n' "$1" "$2"; }
skip() { printf '  WARN  %-26s %s\n' "$1" "$2"; warns=$((warns + 1)); }
bad()  { printf '  FAIL  %-26s %s\n' "$1" "$2"; fails=$((fails + 1)); }

echo "== 主机 =="
[ "$(uname -s)" = Linux ] && ok "内核" "$(uname -r)" || bad "内核" "非 Linux：$(uname -s)"
grep -qiE 'rocky|centos|alma|rhel' /etc/os-release 2>/dev/null &&
  ok "发行版" "$(grep -m1 PRETTY_NAME /etc/os-release | cut -d'"' -f2)" ||
  skip "发行版" "$(grep -m1 PRETTY_NAME /etc/os-release 2>/dev/null | cut -d'"' -f2)"
se=$(getenforce 2>/dev/null || echo N/A)
case "$se" in
  Enforcing) skip "SELinux" "Enforcing——反代打 127.0.0.1 需要 setsebool httpd_can_network_connect，且 /var/lib 路径要打标签" ;;
  Disabled | Permissive) ok "SELinux" "$se" ;;
  *) skip "SELinux" "$se（读不到，按最坏情况处理：装 httpd 相关布尔与文件标签时要确认）" ;;
esac
systemctl --version >/dev/null 2>&1 && ok "systemd" "$(systemctl --version | head -1 | cut -d' ' -f2)" || bad "systemd" "不可用"

echo "== 资源 =="
avail=$(awk '/MemAvailable/ {print int($2 / 1024)}' /proc/meminfo 2>/dev/null) || avail=""
avail=${avail:-0}
[ "$avail" -ge 256 ] && ok "可用内存" "${avail}M" || bad "可用内存" "${avail}M（<256M）"
# 数据目录还没建时 dirname 会指向一个不存在的路径；往上找到第一个存在的目录再看它落在哪块盘。
# 另外：set -e + pipefail 下 `x=$(失败的命令)` 会直接把脚本打死，所以每条都可能失败的赋值都要兜底。
df_path=$PB_DATA_DIR
while [ ! -e "$df_path" ] && [ "$df_path" != "/" ]; do df_path=$(dirname "$df_path"); done
kb=$(df -Pk "$df_path" 2>/dev/null | awk 'NR==2 {print $4}') || kb=""
if [ -n "$kb" ]; then
  gb=$((kb / 1024 / 1024))
  [ "$gb" -ge 2 ] && ok "磁盘余量" "${gb}G" || bad "磁盘余量" "${gb}G（快照+日志至少留 2G）"
fi
timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -q yes &&
  ok "时钟同步" "yes" || skip "时钟同步" "未同步——游标用的是服务端 updated，服务端时钟跳变会让增量拉取乱序"

echo "== PocketBase =="
if [ -x "$PB_ROOT/current/pocketbase" ] 2>/dev/null; then
  v=$("$PB_ROOT/current/pocketbase" --version 2>&1 | head -1) || v="读取失败"
  [ "${v#*"$PB_VERSION"}" != "$v" ] && ok "二进制版本" "$v" || bad "二进制版本" "$v（versions.env 锁的是 $PB_VERSION）"
else
  skip "二进制版本" "没装（先跑 install.sh）"
fi
id -u "$PB_USER" >/dev/null 2>&1 && ok "服务账号" "$(id -u "$PB_USER") nologin=$(getent passwd "$PB_USER" | cut -d: -f7)" ||
  skip "服务账号" "$PB_USER 不存在"
if ss -ltn 2>/dev/null | awk '{print $4}' | grep -q ":$port\$"; then
  bad "端口 $port" "已被占用——PB 只监听回环，撞端口会起不来"
else
  ok "端口 $port" "空闲"
fi
if [ -d "$PB_DATA_DIR" ]; then
  ok "数据目录" "$PB_DATA_DIR（data.db $(wc -c <"$PB_DATA_DIR/data.db" 2>/dev/null || echo 0) bytes，快照 $(ls -1 "$PB_DATA_DIR/backups" 2>/dev/null | wc -l) 份）"
else
  skip "数据目录" "还没有 $PB_DATA_DIR"
fi
mcount=$(ls -1 "$PB_MIGRATIONS_DIR"/*.js 2>/dev/null | wc -l) || mcount=0
[ "$mcount" -ge 5 ] && ok "迁移文件" "$mcount 个" || bad "迁移文件" "只有 $mcount 个（期望 ≥5：001..005）"
hcount=$(ls -1 "${PB_HOOKS_DIR:-$PB_ROOT/pb_hooks}"/*.js 2>/dev/null | wc -l) || hcount=0
if [ "$hcount" -ge 1 ]; then
  ok "pb_hooks" "$hcount 个文件（邀请码闸门靠它，缺了注册就是全开）"
else
  bad "pb_hooks" "$PB_ROOT/pb_hooks 里没有 .js —— invite_codes 表会形同虚设"
fi

echo "== 反代 =="
cname=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -i openresty | head -1) || cname=""
if [ -n "$cname" ]; then
  ok "openresty 容器" "$cname"
  docker exec "$cname" /usr/local/openresty/bin/openresty -t >/dev/null 2>&1 &&
    ok "nginx 配置自检" "syntax ok" || bad "nginx 配置自检" "openresty -t 失败——先修好再加我们的站点"
else
  skip "openresty 容器" "没找到（80/443 现在归谁？）"
fi
PB_SITE=${PB_SITE:-sync}
if [ -d "/opt/1panel/www/sites/$PB_SITE" ]; then
  ok "1Panel 站点" "/opt/1panel/www/sites/$PB_SITE"
  [ -r "/opt/1panel/www/sites/$PB_SITE/ssl/fullchain.pem" ] &&
    ok "证书" "$(openssl x509 -noout -enddate -in "/opt/1panel/www/sites/$PB_SITE/ssl/fullchain.pem" 2>/dev/null | cut -d= -f2)" ||
    skip "证书" "站点目录在但没有证书——1Panel 里签一枚（DNS-01 自动续期在用；/root/.acme.sh 的 cron 是空转的，别按它判断）"
else
  skip "1Panel 站点" "还没有 sites/$PB_SITE——先在 1Panel 建站点+证书，再跑 openresty/install-proxy.sh"
fi

echo
if [ "$fails" -gt 0 ]; then
  echo "结论：$fails 项 FAIL、$warns 项 WARN —— 不要发布"
  exit 1
fi
[ "$warns" -gt 0 ] && { echo "结论：0 项 FAIL、$warns 项 WARN —— 可以发布，但先把 WARN 读一遍"; exit 2; }
echo "结论：全部通过"
