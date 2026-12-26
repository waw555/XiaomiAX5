#!/bin/sh
# Read-only, run while the PS5 is awake and playing.
set -eu
ip=${1:-}
echo "$ip" | awk -F. 'NF!=4{exit 1} {for(i=1;i<=4;i++) if($i!~/^[0-9]+$/ || $i>255)exit 1}' ||
    { echo "sh game.sh IP_PS5"; exit 1; }
mac=$(awk -v ip="$ip" '$1==ip && $3=="0x2" && $6=="br-lan"{print $4;exit}' /proc/net/arp)
[ -n "$mac" ] || { echo "Нет записи ARP в br-lan. Проверьте IP и запустите игру."; exit 1; }
dir=$(mktemp -d /tmp/game.XXXXXX)
trap 'rm -f "$dir"/lan "$dir"/wan "$dir"/start; rmdir "$dir"' EXIT
radio() {
    for iface in wl1 wl0; do
        wlanconfig "$iface" list sta | awk -v m="$mac" -v i="$iface" '
        tolower($1)==tolower(m){print i,"channel",$3,"TX",$4,"RX",$5,"RSSI",$6}'
    done
}
radio
cat /proc/net/dev > "$dir/start"
echo "60 секунд. Играйте как обычно."
ping -c 60 -W 2 "$ip" > "$dir/lan" 2>&1 &
a=$!
ping -c 60 -W 2 1.1.1.1 > "$dir/wan" 2>&1 &
b=$!
wait "$a" || :
wait "$b" || :
radio
for name in lan wan; do
    echo "$name"
    tail -n 3 "$dir/$name"
done
awk '/^ *(wl0|wl1|wifi0|wifi1|eth4):/ {
    if(NR==FNR){err[$1]=$4; drop[$1]=$5; tx[$1]=$12; next}
    print $1,"RX errors",$4-err[$1],"RX drops",$5-drop[$1],"TX errors",$12-tx[$1]
}' "$dir/start" /proc/net/dev
