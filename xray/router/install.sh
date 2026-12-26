#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
dir=/etc/ax5x
page=/usr/lib/lua/luci/view/web/setting/vpn.htm
svc=/etc/init.d/ax5x
fail() { echo "$*" >&2; exit 1; }
hash() { openssl dgst -sha256 "$1" | awk '{print $NF}'; }
grep -q "option HARDWARE 'RA67'" /usr/share/xiaoqiang/xiaoqiang_version &&
grep -q "option ROM '1.0.105'" /usr/share/xiaoqiang/xiaoqiang_version || fail 'Только RA67 1.0.105'
[ "$(id -u)" = 0 ] || fail 'Нужен root'
build_page() {
    cp -p "$1" "$2"
    sed '/<div id="bd">/r panel.htm' "$1" > "$2"
    grep -q 'id="ax5tabs"' "$2" && grep -q 'id="ax5form"' "$2" || fail 'Ошибка шаблона'
}
case ${1:-check} in
tabs)
    cmp -s "$dir/page" "$page" || fail 'Модуль отсутствует или страница изменена'
    [ "$(hash "$dir/previous")" = 4ddac6a5248836d1498a7280f442177d93bc4a7ec713ab378112fd48b307a33a ] || fail 'Проверьте резервную копию'
    build_page "$dir/previous" "$dir/page.new"
    cp -p "$dir/page.new" "$page.ax5x"
    mv "$page.ax5x" "$page"
    mv "$dir/page.new" "$dir/page"
    echo OK; exit 0 ;;
remove)
    [ -s "$dir/previous" ] && [ -s "$dir/page" ] || fail 'Нет резервной копии'
    cmp -s "$dir/page" "$page" || cmp -s "$dir/previous" "$page" || fail 'Страница изменена'
    if [ -f "$svc" ]; then
        cmp -s service "$svc" || fail 'Служба изменена'
        "$svc" stop || :
        "$svc" disable || :
        sleep 6
        if pidof xray >/dev/null || iptables -t nat -L AX5X_WEB -n >/dev/null 2>&1; then fail 'Проверьте остановку Xray'; fi
        rm -f "$svc"
    fi
    cp -p "$dir/previous" "$page.ax5x" && mv "$page.ax5x" "$page"
    for f in previous page nodes.tmp policy.lua render.lua watch.sh nodes.json xray.gz token.json policy.json policy.tmp; do
        rm -f "$dir/$f"
    done
    rmdir "$dir"
    echo OK; exit 0 ;;
update)
    [ -f "$dir/previous" ] || fail 'Сначала установите модуль'
    lua -e 'local t=require("cjson").decode(io.open("nodes.json"):read("*a")); assert(#t>0 and t[1].outbound.protocol=="vless")'
    cp nodes.json "$dir/nodes.tmp" && chmod 600 "$dir/nodes.tmp" && mv "$dir/nodes.tmp" "$dir/nodes.json"
    echo OK; exit 0 ;;
check|install) ;;
*) fail 'check | install | tabs | update | remove' ;;
esac
[ ! -e "$dir" ] && [ ! -e "$svc" ] || fail 'Модуль уже установлен'
[ "$(hash "$page")" = 4ddac6a5248836d1498a7280f442177d93bc4a7ec713ab378112fd48b307a33a ] || fail 'Требуется страница VPN из RU.01'
for tool in lua openssl gunzip netstat iptables stat cmp ip; do command -v "$tool" >/dev/null || fail "$tool"; done
[ "$(df -k /etc | awk 'END{print $4}')" -ge 16384 ] || fail 'Нужно 16 МиБ в /etc'
ip -4 addr show dev br-lan | grep -q 'inet ' || fail 'Требуется IPv4 на br-lan'
awk '/^MemAvailable:/{print "MemAvailable KiB:",$2}' /proc/meminfo
lua -e 'assert(require("cjson"));assert(loadfile("policy.lua"));assert(loadfile("render.lua"))'
iptables -t nat -S PREROUTING >/dev/null
for mod in mac conntrack addrtype; do iptables -m "$mod" -h >/dev/null || fail "$mod"; done
iptables -t nat -j REDIRECT -h >/dev/null
if pidof xray >/dev/null || netstat -lnt | grep -q ':12345 '; then fail 'Порт или Xray занят'; fi
if iptables -t nat -S AX5X_WEB >/dev/null 2>&1 || iptables -S AX5X_IN >/dev/null 2>&1; then fail 'Цепочки заняты'; fi
[ "${1:-check}" = install ] || { echo OK; exit 0; }
[ -s nodes.json ] && [ -s xray.gz ] || fail 'Нужны nodes.json и xray.gz'
lua -e 'local t=require("cjson").decode(io.open("nodes.json"):read("*a")); assert(#t>0 and t[1].outbound.protocol=="vless")'
stage=$(mktemp -d /etc/ax5-stage.XXXXXX)
cp -p "$page" "$stage/previous"
build_page "$page" "$stage/page"
cp policy.lua render.lua watch.sh nodes.json xray.gz "$stage/"
chmod 600 "$stage/nodes.json"
printf '"%s"\n' "$(cat /proc/sys/kernel/random/uuid)" > "$stage/token.json"
[ "$(wc -c < "$stage/token.json")" -gt 32 ] || fail 'Нет CSRF токена'
echo '{"mode":"off"}' > "$stage/policy.json"
mv "$stage" "$dir"
cp service "$svc"
chmod 755 "$svc"
cp -p "$dir/page" "$page.ax5x"
mv "$page.ax5x" "$page"
"$svc" enable
"$svc" start
echo OK
