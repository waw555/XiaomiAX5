#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")"
fail() { echo "$*" >&2; exit 1; }
op=${1:-status}
case "$op" in check|status|install|rollback) ;; *) fail "check | install | status | rollback" ;; esac
root=${2:-/}
root=${root%/}
case "$root" in ""|/*) ;; *) fail "Требуется абсолютный путь" ;; esac
v="$root/usr/share/xiaoqiang/xiaoqiang_version"
grep -q "option HARDWARE 'RA67'" "$v" && grep -q "option ROM '1.0.105'" "$v" || fail "Требуется RA67 1.0.105"
state="$root/etc/ax5-ru02"
cron=etc/crontabs/root
conf=etc/syslog-ng.conf
[ ! -L "$state" ] || fail "$state"
tmp=$(mktemp -d "$root/tmp/ru02.XXXXXX")
lock="$root/tmp/ax5-ru02.lock"
mkdir "$lock" || fail "Установка уже запущена"
trap 'rm -f "$tmp/cron"; rmdir "$tmp" "$lock"' EXIT
if [ -d "$state" ]; then
    cmp -s rotate.sh "$state/rotate.sh" || fail "Проверьте резервную копию $state"
    old="$state/before"
    newcron="$state/newcron"
else
    [ "$op" != rollback ] || fail "Нет резервной копии"
    old=before
    newcron="$tmp/cron"
    [ -f "$root/$cron" ] && [ ! -L "$root/$cron" ] || fail "$cron"
    # Only skip a known, empty executable with the exact Xiaomi cron command.
    ota="$root/usr/sbin/otapredownload"
    skip=0
    if [ -f "$ota" ] && [ ! -L "$ota" ] && [ ! -s "$ota" ]; then skip=1; fi
    awk -v skip="$skip" '
    skip && NF==8 && $1~/^[0-9]+$/ && $2=="3,4,5" && $3=="*" && $4=="*" && $5=="*" &&
       $6=="/usr/sbin/otapredownload" && $7==">/dev/null" && $8=="2>&1" {print "# RU.02 empty OTA: " $0; next}
    {print}' "$root/$cron" > "$newcron"
    if [ ! -e "$root/etc/rc.d/S99stat_points" ] && ! grep -q 'syslog-ng.helper' "$root/$cron"; then
        echo '*/5 * * * * /bin/sh /etc/ax5-ru02/rotate.sh' >> "$newcron"
    fi
fi
before_file() {
    src="$old/$path"
    if [ "$path" = "$cron" ] && [ "$old" = before ]; then src="$root/$cron"; fi
}
after_file() {
    src="after/$path"
    if [ "$path" = "$cron" ]; then src="$newcron"; fi
}
changed=0
total=0
while read -r path; do
    case "$path" in "$cron"|"$conf"|usr/lib/lua/luci/view/*.htm|www/static/js/*.js) ;; *) fail "$path" ;; esac
    case "$path" in *..*) fail "$path" ;; esac
    dst="$root/$path"
    [ -f "$dst" ] && [ ! -L "$dst" ] || fail "$path"
    before_file
    [ -f "$src" ] || fail "$src"
    if [ "$path" != "$cron" ]; then cmp -s "$src" "before/$path" || fail "$path"; fi
    prior=$src
    after_file
    [ -f "$src" ] || fail "$src"
    if cmp -s "$src" "$prior"; then cmp -s "$prior" "$dst" || fail "$path"; continue; fi
    total=$((total+1))
    if cmp -s "$prior" "$dst"; then continue; fi
    [ -d "$state" ] && cmp -s "$src" "$dst" || fail "Неизвестные изменения или нет RU.01: $path"
    changed=$((changed+1))
done < paths
echo "RU.02: $changed/$total"
if [ "$op" = status ]; then exit 0; fi
if [ "$op" != rollback ] && grep -q '^# RU.02 empty OTA:' "$newcron"; then
    ota="$root/usr/sbin/otapredownload"
    [ -f "$ota" ] && [ ! -s "$ota" ] || fail "OTA изменён, сначала выполните откат"
fi
if [ -z "$root" ]; then
    [ "$(id -u)" = 0 ] || fail "Нужен root"
    /usr/sbin/syslog-ng -s -f "$PWD/after/$conf"
    /usr/sbin/syslog-ng -s -f "$PWD/before/$conf"
fi
if [ "$op" = check ]; then echo OK; exit 0; fi
if [ ! -d "$state" ]; then
    stage=$(mktemp -d "$root/etc/ax5-stage.XXXXXX")
    cp -R before "$stage/"
    mkdir "$stage/before/etc/crontabs"
    cp -p "$root/$cron" "$stage/before/$cron"
    cp "$newcron" "$stage/newcron"
    cp rotate.sh "$stage/"
    mv "$stage" "$state"
    old="$state/before"
    newcron="$state/newcron"
fi
apply_files() {
    while read -r path; do
        dst="$root/$path"
        if [ "$1" = install ]; then after_file; else before_file; fi
        cmp -s "$src" "$dst" && continue
        file=$(mktemp "$dst.XXXXXX") || return 1
        cp -p "$dst" "$file" && cat "$src" > "$file" &&
            cmp -s "$src" "$file" && mv -f "$file" "$dst" ||
            { rm -f "$file"; return 1; }
    done < paths
    if [ -z "$root" ]; then
        /etc/init.d/syslog-ng reload && /etc/init.d/cron restart || return 1
    fi
    return 0
}
if ! apply_files "$op"; then
    if [ "$op" = install ]; then apply_files rollback || fail "Проверьте откат вручную"; fi
    fail "Ошибка применения. Проверьте status"
fi
echo OK
