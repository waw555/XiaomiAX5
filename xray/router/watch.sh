#!/bin/sh
set -eu
umask 077
cd /etc/ax5x
run=/tmp/ax5x
[ -d "$run" ] || mkdir "$run"
[ ! -L "$run" ] && [ "$(stat -c %u:%a "$run")" = 0:700 ] || exit 1
export GOMEMLIMIT=18MiB GOMAXPROCS=2
pid=
status() { echo "$1" > "$run/status"; }
nat() { iptables -t nat "$@"; }
detach() {
    nat -D PREROUTING -i br-lan -p tcp -j AX5X_WEB 2>/dev/null || :
    nat -F AX5X_WEB 2>/dev/null || :
    nat -X AX5X_WEB 2>/dev/null || :
}
stop_engine() {
    detach
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
        pid=
    fi
    iptables -D INPUT -p tcp --dport 12345 -j AX5X_IN 2>/dev/null || :
    iptables -F AX5X_IN 2>/dev/null || :
    iptables -X AX5X_IN 2>/dev/null || :
    rm -f "$run/config.json" "$run/macs" "$run/xray"
}
trap 'stop_engine; status "Остановлен"' EXIT
trap 'exit 0' TERM INT
available() { awk -v n="$1" '$1=="MemAvailable:" {ok=($2>=n)} END {exit !ok}' /proc/meminfo; }
rules() {
    nat -N AX5X_WEB || return 1
    nat -A AX5X_WEB -m addrtype --dst-type LOCAL -j RETURN || return 1
    for net in 0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/3; do
        nat -A AX5X_WEB -d "$net" -j RETURN || return 1
    done
    while read -r mac; do
        for port in 80 443; do
            nat -A AX5X_WEB -p tcp --dport "$port" -m mac --mac-source "$mac" -j REDIRECT --to-ports 12345 || return 1
        done
    done < "$run/macs"
    nat -I PREROUTING 1 -i br-lan -p tcp -j AX5X_WEB
}
activate() {
    available 63488 && [ "$(df -k /tmp | awk 'END{print $4}')" -ge 40000 ] ||
        { status "Не хватает доступной памяти"; return 1; }
    status "Ошибка распаковки или проверки ядра"
    gunzip -c xray.gz > "$run/xray" || return 1
    echo "097d2bec557a9254e54fb326a1a7214644dfaa1d4bda0d8136fd1ca0c8da2e6a" > "$run/expected"
    openssl dgst -sha256 "$run/xray" | awk '{print $NF}' > "$run/actual"
    cmp -s "$run/expected" "$run/actual" || return 1
    chmod 700 "$run/xray" || return 1
    status "Ошибка проверки конфигурации Xray"
    "$run/xray" run -test -config "$run/config.json" >/dev/null 2>&1 || return 1
    status "Недоступны правила iptables или порт 12345"
    if netstat -lnt | grep -q ':12345 '; then return 1; fi
    iptables -N AX5X_IN || return 1
    iptables -A AX5X_IN -i br-lan -m conntrack --ctstate DNAT -j ACCEPT || return 1
    iptables -A AX5X_IN -j DROP || return 1
    iptables -I INPUT 1 -p tcp --dport 12345 -j AX5X_IN || return 1
    "$run/xray" run -config "$run/config.json" >/dev/null 2>&1 &
    pid=$!
    sleep 2
    kill -0 "$pid" && netstat -lnt | grep -q ':12345 ' || return 1
    rules || return 1
    status "Xray запущен. Доступность сервера не проверена"
}
stop_engine
last=
while :; do
    key=$(stat -c '%i:%Y' policy.json nodes.json)
    if [ "$key" != "$last" ]; then
        last=$key
        stop_engine
        lan=$(ip -4 addr show dev br-lan | awk '/inet / {split($2,a,"/");print a[1];exit}')
        if mode=$(lua render.lua "$lan" 2>/dev/null); then
            if [ "$mode" = on ]; then activate || stop_engine
            else status "Выключено"; fi
        else status "Выберите сервер заново"; fi
    elif [ -n "$pid" ]; then
        if ! kill -0 "$pid" || ! available 10240 ||
           ! nat -C PREROUTING -i br-lan -p tcp -j AX5X_WEB 2>/dev/null ||
           ! iptables -C INPUT -p tcp --dport 12345 -j AX5X_IN 2>/dev/null; then
            stop_engine
            status "Остановлен. Проверьте память и правила сети"
        fi
    fi
    sleep 5
done
