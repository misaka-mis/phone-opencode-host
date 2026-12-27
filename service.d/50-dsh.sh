#!/system/bin/sh
# Magisk 开机脚本：主 dsh 看护（运行在 root/magisk 域，只做探活）
# 手机已授权 Termux 的 su，所以这里直接用 su <termux-uid> 切进 Termux 域执行，
# 不必像平板那样绕 Termux 的 RUN_COMMAND 服务。
# 安装位置: /data/adb/service.d/50-dsh.sh   日志: /data/local/tmp/dsh-boot.log
#
# 注意：这台机器的 su 不在 /system/bin（不存在），
#       实际路径是 /debug_ramdisk/su -> magisk。脚本里做了多路径探测。
LOG=/data/local/tmp/dsh-boot.log
PIDF=/data/local/tmp/dsh-watchdog.pid
H=/data/data/com.termux/files/home
TERMUX_UID="${TERMUX_UID:?Please set TERMUX_UID (run id -u in Termux)}"
URL=http://127.0.0.1:3180/

# 找一个能用的 su
find_su() {
  for c in /debug_ramdisk/su /system/bin/su /system/xbin/su /sbin/su; do
    [ -x "$c" ] && { echo "$c"; return 0; }
  done
  command -v su 2>/dev/null && return 0
  return 1
}

# 已有存活的 --loop 实例就直接退出（pid 复用也会被进程名校验挡住）
alive_watchdog() {
  [ -f "$PIDF" ] || return 1
  OLD=$(cat "$PIDF" 2>/dev/null)
  [ -n "$OLD" ] || return 1
  kill -0 "$OLD" 2>/dev/null || return 1
  ps -ef 2>/dev/null | awk -v p="$OLD" '$2 == p' | grep -q '50-dsh\.sh --loop' || return 1
  return 0
}

# 第一次被调用：用 setsid 重新执行自己并立刻退出，保证不被开机流程或调用者的挂断信号带走
if [ "$1" != "--loop" ]; then
  alive_watchdog && exit 0
  chmod 666 "$LOG" 2>/dev/null
  if [ -x /system/bin/setsid ]; then
    /system/bin/setsid /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null &
  else
    ( /system/bin/sh "$0" --loop >> "$LOG" 2>&1 < /dev/null ) &
  fi
  exit 0
fi

echo $$ > "$PIDF"
chmod 666 "$PIDF" 2>/dev/null

logmsg() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
  SZ=$(wc -c < "$LOG" 2>/dev/null)
  if [ "$SZ" -gt 204800 ] 2>/dev/null; then
    tail -400 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
  fi
}

# 切进 Termux 域执行 dsh-boot.sh
trigger() {
  SU=$(find_su)
  if [ -z "$SU" ]; then
    logmsg "!! 找不到可用的 su"
    return 1
  fi
  "$SU" "$TERMUX_UID" -c "/system/bin/sh $H/dsh-boot.sh" >> "$LOG" 2>&1
}

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 300 ]; do
  i=$((i + 1)); sleep 2
done
sleep 10

logmsg "=== 看护启动 (pid $$) su=$(find_su) ==="
fail=0
while :; do
  if /system/bin/curl -s -o /dev/null -m 5 "$URL" 2>/dev/null; then
    if [ "$fail" -ne 0 ]; then logmsg "3180 恢复"; fi
    fail=0
  else
    fail=$((fail + 1))
    logmsg "3180 无响应（连续 $fail 次）-> 拉起"
    trigger
    sleep 25
  fi
  sleep 60
done
