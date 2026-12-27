#!/system/bin/sh
# mcode-gateway 手机 cloudflared 隧道看护：保证 phone-mcp.example.com 在手机上一直可用
PATH=/product/bin:/debug_ramdisk:/system/bin:/system/xbin:/sbin
export PATH
umask 022
LOG=/data/local/tmp/mcode-cloudflared.log
PIDF=/data/local/tmp/mcode-cloudflared.pid
PROOT=/data/data/com.termux/files/usr/bin/proot
ROOTFS=/data/data/com.termux/files/home/.phone-agent-host/alpine
CF=/data/adb/mcode-gateway/cloudflared
CFG=/data/adb/mcode-gateway/cloudflared.yml
RESOLV=/data/adb/mcode-gateway/resolv.conf

logmsg() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

alive() {
  ps -A -o ARGS 2>/dev/null | grep -q '[c]loudflared --no-autoupdate --config /data/adb/mcode-gateway/cloudflared.yml'
}

start_cf() {
  setsid "$PROOT" -r "$ROOTFS" -b /data/adb/mcode-gateway:/data/adb/mcode-gateway -b "$RESOLV":/etc/resolv.conf -b /dev -b /proc -b /sys -w / "$CF" --no-autoupdate --config "$CFG" tunnel run >> "$LOG" 2>&1 < /dev/null &
}

alive_watchdog() {
  [ -f "$PIDF" ] || return 1
  p=$(cat "$PIDF" 2>/dev/null) || return 1
  kill -0 "$p" 2>/dev/null || return 1
  ps -A -o PID,ARGS 2>/dev/null | awk -v p="$p" '$1 == p' | grep -q '64-mcode-cloudflared.sh --loop'
}

if [ "$1" != "--loop" ]; then
  alive_watchdog && exit 0
  if [ -x /system/bin/setsid ]; then
    /system/bin/setsid /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null &
  else
    ( /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null ) &
  fi
  exit 0
fi

echo $$ > "$PIDF"
logmsg 'cloudflared watchdog started'
while :; do
  if ! alive; then
    logmsg 'cloudflared down, starting'
    start_cf
  fi
  sleep 30
done
