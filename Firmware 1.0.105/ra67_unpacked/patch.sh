#!/bin/sh
set -eu
cd "$(dirname "$0")"
root=${2:-/}
root=${root%/}
fail() { echo "$*" >&2; exit 1; }
case ${1:-} in check|install|rollback) ;; *) fail "check | install | rollback [rootfs]" ;; esac
version="$root/usr/share/xiaoqiang/xiaoqiang_version"
grep -q "option HARDWARE 'RA67'" "$version" &&
grep -q "option ROM '1.0.105'" "$version" || fail "Требуется RA67 1.0.105"
[ -s files.txt ] || fail "Нет списка файлов"
for css in init.bafcca63b0a9804a212d94e2124bb181 main.201a534340f1b401c332142775a16ee8; do
    [ -s "$root/www/static/css/$css.css" ] || fail "Нет штатного CSS $css"
done
footer=usr/lib/lua/luci/view/web/inc/footer.htm
original_file() {
    original="original/$path"
    if [ "$path" = "$footer" ] && [ -f "$root/rom/$footer" ]; then
        original="$root/rom/$footer"
        cmp -s "$original" "original/$path" || cmp -s "$original" xqrepack.htm ||
            fail "Неизвестная версия footer.htm"
    fi
}
# Check the whole set before writing. Accept partial installs for recovery.
while IFS=' ' read -r kind path; do
    case "$path" in
        *..*|*[!A-Za-z0-9_./-]*) fail "$path" ;;
        www/*.html|www/xiaoqiang/web/css/layout.css|www/static/js/*.js|usr/lib/lua/luci/view/*.htm|usr/lib/lua/luci/view/*.html) ;;
        *) fail "Вне интерфейса $path" ;;
    esac
    parent=${path%/*}
    while [ -n "$parent" ]; do
        [ -d "$root/$parent" ] && [ ! -L "$root/$parent" ] || fail "$parent"
        case "$parent" in */*) parent=${parent%/*} ;; *) break ;; esac
    done
    dst="$root/$path"
    [ -s "translation_ru/$path" ] || fail "Нет перевода $path"
    [ ! -L "$dst" ] || fail "Ссылка $path"
    if [ "$path" = usr/lib/lua/luci/view/web/setting/wifi.htm ] &&
        cmp -s previous-wifi.htm "$dst"; then continue; fi
    case "$kind" in
        replace) [ -s "original/$path" ] || fail "Нет оригинала $path"
                 original_file
                 cmp -s "$original" "$dst" && continue ;;
        add) [ -e "$dst" ] || continue ;;
        *) fail "Ошибка списка" ;;
    esac
    cmp -s "translation_ru/$path" "$dst" || fail "Файл изменён или отсутствует $path"
done < files.txt
[ "$1" != check ] || { echo OK; exit 0; }
while IFS=' ' read -r kind path; do
    dst="$root/$path"
    src="translation_ru/$path"
    if [ "$1" = rollback ]; then
        if [ "$kind" = add ]; then
            if [ -e "$dst" ]; then
                cmp -s "$src" "$dst" && rm "$dst" || fail "$path"
            fi
            continue
        fi
        original_file
        src="$original"
    fi
    cmp -s "$src" "$dst" && continue
    tmp="$dst.ru.$$"
    (set -C; cat "$src" > "$tmp") && chmod 644 "$tmp" &&
        cmp -s "$src" "$tmp" && mv -f "$tmp" "$dst" || fail "Ошибка записи $tmp"
done < files.txt
echo OK
