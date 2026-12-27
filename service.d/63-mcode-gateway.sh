#!/system/bin/sh
# MiniMax Code 手机网关：root 开机自启 + 看护
# 网关和 mcode 都以 root 运行，数据在 /data/adb/mcode-gateway。
PATH=/product/bin:/debug_ramdisk:/system/bin:/system/xbin:/sbin
export PATH
umask 077
LOG=/data/local/tmp/mcode-gateway.log
PIDF=/data/local/tmp/mcode-gateway.pid
CTL=/data/adb/mcode-gateway/mcode-gateway-ctl.sh

logmsg() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

alive() {
  [ -f "$PIDF" ] || return 1
  p=$(cat "$PIDF" 2>/dev/null) || return 1
  kill -0 "$p" 2>/dev/null || return 1
  ps -A -o PID,ARGS 2>/dev/null | awk -v p="$p" '$1 == p' | grep -q '63-mcode-gateway.sh --loop'
}

if [ "$1" != "--loop" ]; then
  alive && exit 0
  chmod 644 "$LOG" 2>/dev/null
  if [ -x /system/bin/setsid ]; then
    /system/bin/setsid /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null &
  else
    ( /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null ) &
  fi
  exit 0
fi

echo $$ > "$PIDF"
logmsg 'watchdog started'
while :; do
  if [ -x "$CTL" ]; then
    out=$(/system/bin/sh "$CTL" status 2>&1) || out="status-failed: $out"
    case "$out" in
      *running*) ;;
      *) logmsg "gateway down ($out), starting"; /system/bin/sh "$CTL" start >> "$LOG" 2>&1 ;;
    esac
  else
    logmsg "ctl missing: $CTL"
  fi
  sleep 30
done
