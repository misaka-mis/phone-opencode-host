#!/system/bin/sh
# 让 adbd 常驻固定 TCP 端口，重启后自动恢复
setprop persist.adb.tcp.port 5555
setprop service.adb.tcp.port 5555
stop adbd
start adbd
