#!/system/bin/sh
# 62-openautoglm-bridge-autostart.sh — 开机自动恢复并看护 OpenAutoGLM 本机桥接
# 安装：su -c 'sh /sdcard/Download/install-openautoglm-autostart.sh'
# 作用：开机后确保无障碍服务启用、必要时拉起 OpenAutoGLM，并每 30 秒检查
#       127.0.0.1:18082；掉线时自动恢复。不恢复 Portal，不改网络/ADB 设置。

PATH=${AUTOGLM_PATH:-/product/bin:/debug_ramdisk:/system/bin:/system/xbin:/sbin}
export PATH
umask 077

PKG=com.example.open_autoglm_android
ACTIVITY="$PKG/.MainActivity"
COMPONENT="$PKG/$PKG.service.AutoGLMAccessibilityService"
PORT=18082
STATE=${AUTOGLM_STATE:-/data/adb/openautoglm-bridge.state}
LOCK=${AUTOGLM_LOCK:-/data/adb/openautoglm-bridge.lock}
PIDFILE=${AUTOGLM_PIDFILE:-/data/adb/openautoglm-bridge.pid}

set_state() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$1" > "$STATE" 2>/dev/null || true
}

bridge_up() {
    ss -H -lnt 2>/dev/null | awk -v port="$PORT" '$4 ~ (":" port "$") {ok=1} END {exit !ok}'
}

ensure_accessibility() {
    cur=$(settings get secure enabled_accessibility_services 2>/dev/null)
    case "$cur" in ''|null) cur='' ;; esac
    case ":$cur:" in
        *":$COMPONENT:"*) ;;
        *)
            if [ -n "$cur" ]; then
                settings put secure enabled_accessibility_services "$cur:$COMPONENT" >/dev/null 2>&1 || return 1
            else
                settings put secure enabled_accessibility_services "$COMPONENT" >/dev/null 2>&1 || return 1
            fi
            ;;
    esac
    if [ "$(settings get secure accessibility_enabled 2>/dev/null)" != "1" ]; then
        settings put secure accessibility_enabled 1 >/dev/null 2>&1 || return 1
    fi
    return 0
}

re_enable_accessibility() {
    cur=$(settings get secure enabled_accessibility_services 2>/dev/null)
    case "$cur" in ''|null) cur='' ;; esac
    rest=''
    old_ifs=$IFS
    IFS=:
    for item in $cur; do
        [ -n "$item" ] || continue
        [ "$item" = "$COMPONENT" ] && continue
        if [ -n "$rest" ]; then
            rest="$rest:$item"
        else
            rest="$item"
        fi
    done
    IFS=$old_ifs

    if [ -n "$rest" ]; then
        settings put secure enabled_accessibility_services "$rest" >/dev/null 2>&1
    else
        settings put secure enabled_accessibility_services "" >/dev/null 2>&1
    fi
    sleep 1
    if [ -n "$rest" ]; then
        settings put secure enabled_accessibility_services "$rest:$COMPONENT" >/dev/null 2>&1
    else
        settings put secure enabled_accessibility_services "$COMPONENT" >/dev/null 2>&1
    fi
    settings put secure accessibility_enabled 1 >/dev/null 2>&1
}

launch_activity() {
    out=$(am start --user 0 -n "$ACTIVITY" 2>&1)
    case "$out" in
        *Error*|*Exception*|*Permission*)
            monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
            return 0
            ;;
    esac
    sleep 1
    if ! pidof "$PKG" >/dev/null 2>&1; then
        monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    fi
    return 0
}

recover() {
    cur=$(settings get secure enabled_accessibility_services 2>/dev/null)
    case "$cur" in ''|null) cur='' ;; esac
    case ":$cur:" in
        *":$COMPONENT:"*) was_missing=0 ;;
        *) was_missing=1 ;;
    esac
    if [ "$(settings get secure accessibility_enabled 2>/dev/null)" != "1" ]; then
        was_missing=1
    fi

    if [ "$was_missing" = "1" ]; then
        set_state "down: enabling accessibility service"
    else
        set_state "down: bridge not listening"
    fi

    ensure_accessibility
    sleep 3
    if bridge_up; then
        set_state "recovered: accessibility ensured"
        return 0
    fi

    if ! pidof "$PKG" >/dev/null 2>&1; then
        set_state "down: launching OpenAutoGLM"
        launch_activity
        sleep 3
        if bridge_up; then
            set_state "recovered: app launched"
            return 0
        fi
    fi

    if [ "$was_missing" = "0" ]; then
        set_state "down: re-enabling accessibility service"
        re_enable_accessibility
        sleep 3
        if bridge_up; then
            set_state "recovered: accessibility re-enabled"
            return 0
        fi
    fi

    set_state "down: final launch + re-enable"
    launch_activity
    sleep 2
    re_enable_accessibility
    sleep 3
    if bridge_up; then
        set_state "recovered: final re-enable"
        return 0
    fi

    proc=stopped
    pidof "$PKG" >/dev/null 2>&1 && proc=running
    cur=$(settings get secure enabled_accessibility_services 2>/dev/null)
    case ":$cur:" in
        *":$COMPONENT:"*) en=enabled ;;
        *) en=missing ;;
    esac
    set_state "down: recovery failed (process=$proc accessibility=$en)"
    return 1
}

wait_boot() {
    i=0
    while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 150 ]; do
        sleep 2
        i=$((i + 1))
    done
    sleep 2
}

watch_loop() {
    printf '%s\n' "$$" > "$PIDFILE" 2>/dev/null || true
    while :; do
        if bridge_up; then
            set_state "up"
            sleep 30
        else
            if recover; then
                sleep 30
            else
                sleep 60
            fi
        fi
    done
}

start_detached() {
    if [ -x /data/adb/magisk/busybox ]; then
        /data/adb/magisk/busybox setsid /system/bin/sh "$0" --daemon </dev/null >/dev/null 2>&1 &
    else
        /system/bin/sh "$0" --daemon </dev/null >/dev/null 2>&1 &
    fi
}

case "${1:---watch}" in
    --once)
        wait_boot
        if bridge_up; then
            set_state "up"
        else
            recover
        fi
        bridge_up
        ;;
    --watch)
        start_detached
        ;;
    --daemon)
        wait_boot
        if [ -x /data/adb/magisk/busybox ]; then
            exec /data/adb/magisk/busybox flock -n "$LOCK" /system/bin/sh "$0" --locked
        fi
        exec /system/bin/sh "$0" --locked
        ;;
    --locked)
        watch_loop
        ;;
    *)
        exit 2
        ;;
esac
