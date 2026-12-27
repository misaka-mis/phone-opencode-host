#!/system/bin/sh
# Keep the stock ADB TLS server and give it a stable Wi-Fi ingress port.
PATH=/system/bin:/system/xbin
export PATH
umask 077

ADB_PORT=15555
ADB_CHAIN=PKX_ADB_FIXED_V1
STATE=/data/adb/pkx-fixed-ports.state

nat() { /system/bin/iptables -w 2 -t nat "$@"; }

adb_jump() {
    operation=$1
    shift
    nat "$operation" PREROUTING "$@" -i wlan0 -p tcp --dport "$ADB_PORT" -j "$ADB_CHAIN"
}

adb_tls_port() {
    [ "$(getprop persist.adb.tls_server.enable)" = 1 ] || return 1
    [ "$(settings get global adb_wifi_enabled)" = 1 ] || return 1
    port=$(getprop service.adb.tls.port)
    if [ -z "$port" ]; then
        port=$(dumpsys -t 2 adb | awk -F= '/^[[:space:]]*tls_port=[0-9]+[[:space:]]*$/ {print $2+0; exit}')
    fi
    case "$port" in ''|*[!0-9]*) return 1 ;; esac
    [ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || return 1
    ss -H -lntp | awk -v port="$port" '$4 ~ (":" port "$") && /"adbd"/ {ok=1} END {exit !ok}' || return 1
    printf '%s\n' "$port"
}

sync_adb() {
    port=$(adb_tls_port) || port=''
    address=$(ip -4 -o addr show dev wlan0 scope global | awk '{sub(/\/.*/, "", $4); print $4; exit}')
    [ -n "$address" ] || port=''
    if [ -z "$port" ] || [ "$port" = "$ADB_PORT" ]; then
        if adb_jump -C >/dev/null 2>&1; then adb_jump -D || return 1; fi
        printf '%s\n' "${port:-off}"
        return
    fi

    # Never shadow a real listener on the selected ingress port.
    if ss -H -lnt | awk -v port="$ADB_PORT" '$4 ~ (":" port "$") {ok=1} END {exit !ok}'; then
        if adb_jump -C >/dev/null 2>&1; then adb_jump -D || return 1; fi
        echo 'fixed port is already in use' >&2
        return 1
    fi
    nat -S "$ADB_CHAIN" >/dev/null 2>&1 || nat -N "$ADB_CHAIN" || return 1
    if ! nat -C "$ADB_CHAIN" -d "$address/32" -p tcp -j REDIRECT --to-ports "$port" >/dev/null 2>&1; then
        if nat -S "$ADB_CHAIN" | grep -q "^-A $ADB_CHAIN "; then
            nat -R "$ADB_CHAIN" 1 -d "$address/32" -p tcp -j REDIRECT --to-ports "$port" || return 1
        else
            nat -A "$ADB_CHAIN" -d "$address/32" -p tcp -j REDIRECT --to-ports "$port" || return 1
        fi
    fi
    adb_jump -C >/dev/null 2>&1 || adb_jump -I 1 || return 1
    printf '%s\n' "$port"
}

case "${1:---watch}" in
    --once)
        target=$(sync_adb) || exit 1
        printf 'ADB %s -> %s\n' "$ADB_PORT" "$target"
        ;;
    --watch)
        exec /data/adb/magisk/busybox flock -n /data/adb/pkx-fixed-ports.lock /system/bin/sh "$0" --locked
        ;;
    --locked)
        printf '%s\n' "$$" >/data/adb/pkx-fixed-ports.pid
        while :; do
            target=$(sync_adb 2>/dev/null) || target=error
            printf 'ADB %s -> %s\n' "$ADB_PORT" "$target" >"$STATE"
            sleep 5
        done
        ;;
    *) exit 2 ;;
esac
