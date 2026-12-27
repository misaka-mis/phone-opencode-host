#!/system/bin/sh
# Droidspaces autostart hook added 2026-12-20
# Magisk service.d (late_start service): wait for boot_completed, then start
# every container whose container.config has run_at_boot=1.
DS=/data/local/Droidspaces/bin/droidspaces
CC=/data/local/Droidspaces/Containers
LOG=/data/local/Droidspaces/Logs/autostart-service-d.log
mkdir -p /data/local/Droidspaces/Logs 2>/dev/null
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }
log "service.d autostart hook started"
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ $i -lt 240 ]; do sleep 1; i=$((i+1)); done
log "boot_completed=$(getprop sys.boot_completed) after wait ${i}s user=$(dumpsys user 2>/dev/null | grep -m1 'State:')"
[ -x "$DS" ] || { log "ERROR: droidspaces binary missing"; exit 1; }
log "mode: $("$DS" mode 2>&1 | head -1)"
for img in "$CC"/*/rootfs.img; do [ -f "$img" ] && chcon u:object_r:vold_data_file:s0 "$img" 2>/dev/null; done
for cfg in "$CC"/*/container.config; do
  [ -f "$cfg" ] || continue
  grep -q '^run_at_boot=1' "$cfg" || continue
  name=$(sed -n 's/^name=//p' "$cfg" | head -1)
  [ -n "$name" ] || name=$(basename "$(dirname "$cfg")")
  pid=$("$DS" --config "$cfg" pid 2>/dev/null)
  if [ -n "$pid" ] && [ "$pid" != "NONE" ]; then log "$name already running (pid $pid)"; continue; fi
  ok=0; attempt=1
  while [ $attempt -le 3 ]; do
    log "starting $name (attempt $attempt)"
    "$DS" --config "$cfg" start >> "$LOG" 2>&1
    pid=$("$DS" --config "$cfg" pid 2>/dev/null)
    if [ -n "$pid" ] && [ "$pid" != "NONE" ]; then ok=1; log "SUCCESS: $name running (pid $pid)"; break; fi
    log "FAILED attempt $attempt for $name"; attempt=$((attempt+1)); sleep 8
  done
  [ $ok -eq 1 ] || log "ERROR: $name failed after 3 attempts"
done
log "service.d autostart hook done"
exit 0
