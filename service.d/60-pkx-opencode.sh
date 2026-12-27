#!/system/bin/sh
# Stable host-local IPv4 for Android clients; start OpenCode after the user unlocks.
PATH=/product/bin:/debug_ramdisk:/system/bin:/system/xbin:/sbin
export PATH
umask 077
address="${OPENCODE_HOST:-10.253.75.1}"
port=49375
owner="${TERMUX_UID:?Please set TERMUX_UID (run id -u in Termux)}"
control=/data/data/com.termux/files/home/.phone-agent-host/control
pidfile=/data/data/com.termux/files/home/.phone-agent-host/run/opencode.pid
state=/data/adb/pkx-opencode.state
logfile=/data/adb/pkx-opencode.log
su_bin=$(command -v su) || exit 1

log() {
    line="$(date '+%Y-%m-%d %H:%M:%S') $*"
    printf '%s\n' "$line" >> "$logfile" 2>/dev/null
    printf '%s\n' "$line" > "$state" 2>/dev/null
}

set_state() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" > "$state" 2>/dev/null
}

iptables -w 2 -C INPUT ! -i lo -d "$address/32" -p tcp --dport "$port" -j REJECT 2>/dev/null ||
    iptables -w 2 -I INPUT 1 ! -i lo -d "$address/32" -p tcp --dport "$port" -j REJECT || {
        log "iptables rule setup failed"
        exit 1
    }
if ! ip -4 -o addr show dev lo | grep -Fq " $address/32 "; then
    if ip -4 -o addr show | grep -Fq " $address/"; then
        log "address $address already exists on another interface"
        exit 1
    fi
    ip addr add "$address/32" dev lo || {
        log "ip addr add failed"
        exit 1
    }
fi

log "boot wait start; waiting for user unlock / Termux CE data"
ticks=0
while :; do
    if [ -x "$control" ]; then
        result=$("$su_bin" "$owner" -c "$control start-opencode" 2>&1)
        rc=$?
        if [ "$rc" -eq 0 ]; then
            sleep 2
            pid=$(cat "$pidfile" 2>/dev/null || true)
            if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
                log "opencode running as uid=$owner pid=$pid"
                exit 0
            fi
            reason="start-opencode returned 0 but pid not alive"
        else
            reason="start-opencode failed rc=$rc: $result"
        fi
    else
        reason="waiting for user unlock / Termux CE data"
    fi
    ticks=$((ticks + 1))
    if [ "$ticks" -ge 30 ]; then
        ticks=0
        set_state "$reason"
    fi
    sleep 2
done
