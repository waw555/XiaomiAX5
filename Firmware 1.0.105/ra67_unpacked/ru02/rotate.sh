#!/bin/sh
# Keep a single private snapshot in RAM. Leave syslog-ng's open inode intact.
set -eu
umask 077
file=/tmp/messages
[ -f "$file" ] && [ ! -L "$file" ] || exit 0
[ "$(stat -c %s "$file")" -ge 1048576 ] || exit 0
dir=/tmp/ax5-ru02-logs
if [ ! -d "$dir" ]; then mkdir "$dir"; fi
[ ! -L "$dir" ] && [ "$(stat -c %u:%a "$dir")" = 0:700 ] || exit 1
tmp=$(mktemp "$dir/log.XXXXXX")
trap 'rm -f "$tmp"' EXIT
tail -c 524288 "$file" > "$tmp"
[ "$(stat -c %s "$tmp")" = 524288 ]
mv -f "$tmp" "$dir/previous"
: > "$file"
