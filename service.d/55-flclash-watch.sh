#!/system/bin/sh
# FlClash VPN 看护（root 常驻）：进程没了或 tun0 掉了就自动拉起
LOG=/data/local/tmp/flclash-watch.log
PKG=com.follow.clash
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

if [ "$1" = "boot" ]; then sleep 40; fi

while true; do
  if ! pidof "$PKG" >/dev/null 2>&1; then
    log "进程不在，拉起"
    monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    sleep 15
  elif ! ip -o addr 2>/dev/null | grep -q tun0; then
    log "进程在但 tun0 掉了，重启客户端"
    am force-stop "$PKG"
    sleep 2
    monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    sleep 15
  fi
  sleep 60
done
