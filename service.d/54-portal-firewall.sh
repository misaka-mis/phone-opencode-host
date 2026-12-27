#!/system/bin/sh
# netd may rebuild chains after boot; re-assert the loopback-only rule late.
PORT=8780
for tool in /system/bin/iptables /system/bin/ip6tables; do
  [ -x "$tool" ] || continue
  "$tool" -C INPUT ! -i lo -p tcp --dport "$PORT" -j DROP 2>/dev/null || \
    "$tool" -I INPUT 1 ! -i lo -p tcp --dport "$PORT" -j DROP
done
