#!/bin/sh
# Run inside the DroidSpace ubuntu container as root.
# Installs the persistent auto-start launcher for Google Antigravity App on
# dedicated Xvfb :98 and x11vnc :5901 (separate from ChatGPT :99/:5900).
set -eu

export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Make sure the app tree is traversable by the non-root ubuntu user.
chmod 755 /opt/antigravity-app

cat > /root/start-antigravity-xvfb.sh <<'EOS'
#!/bin/sh
# Antigravity App launcher: dedicated X display :98 + VNC 5901.
# Isolated from the existing ChatGPT stack (:99 / 5900).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

APP=/opt/antigravity-app/antigravity-app
APPLOG=/var/log/antigravity-app.log
XVFBLOG=/var/log/xvfb-antigravity.log
VNCLOG=/var/log/x11vnc-antigravity.log
RUNTIME=/tmp/runtime-ubuntu

# 1) dedicated Xvfb on :98 (reuse if the display already answers)
if ! DISPLAY=:98 xdotool getdisplaygeometry >/dev/null 2>&1; then
  rm -f /tmp/.X98-lock /tmp/.X11-unix/X98
  Xvfb :98 -screen 0 2640x1216x24 -ac +extension GLX +render -noreset >"$XVFBLOG" 2>&1 &
  i=0
  while [ "$i" -lt 20 ]; do
    DISPLAY=:98 xdotool getdisplaygeometry >/dev/null 2>&1 && break
    sleep 1
    i=$((i+1))
  done
fi

# 2) dedicated x11vnc on 5901 (reuse if already listening in this namespace)
if ! ss -ltn 2>/dev/null | grep -q ':5901 '; then
  setsid nohup x11vnc -display :98 -forever -shared \
    -rfbauth /root/.vnc/passwd -rfbport 5901 -listen 0.0.0.0 \
    -o "$VNCLOG" >/dev/null 2>&1 </dev/null &
  sleep 1
fi

# 3) runtime dir and log ownership for ubuntu
mkdir -p "$RUNTIME"
chown ubuntu:ubuntu "$RUNTIME"
chmod 700 "$RUNTIME"
touch "$APPLOG"
chown ubuntu:ubuntu "$APPLOG"

# 4) stop a previous instance of this app inside the current namespace only
for p in $(ls /proc | grep -E '^[0-9]+$'); do
  cmd=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null) || continue
  case "$cmd" in
    *"/opt/antigravity-app/"*)
      kill "$p" 2>/dev/null || true
      ;;
  esac
done
sleep 1

# 5) launch as ubuntu; cwd must be the app dir so libffmpeg.so resolves
su ubuntu -c 'cd /opt/antigravity-app || exit 1
export LD_LIBRARY_PATH=/opt/antigravity-app:/opt/antigravity-app/lib
export DISPLAY=:98 HOME=/home/ubuntu XDG_RUNTIME_DIR=/tmp/runtime-ubuntu LANG=C.UTF-8
export HTTP_PROXY=http://<BRIDGE_IP>:7890 HTTPS_PROXY=http://<BRIDGE_IP>:7890 ALL_PROXY=http://<BRIDGE_IP>:7890
export NO_PROXY=127.0.0.1,localhost,::1
setsid nohup ./antigravity-app --no-sandbox --disable-gpu --disable-dev-shm-usage --force-device-scale-factor=2 --proxy-server=http://<BRIDGE_IP>:7890 --password-store=basic >>/var/log/antigravity-app.log 2>&1 </dev/null &'

# 6) wait for a visible window (max 40s), then place it
i=0
wid=""
while [ "$i" -lt 40 ]; do
  for w in $(DISPLAY=:98 xdotool search --onlyvisible --name '.' 2>/dev/null); do
    nm=$(DISPLAY=:98 xdotool getwindowname "$w" 2>/dev/null)
    case "$nm" in
      *Antigravity*|*antigravity*) wid="$w"; break ;;
    esac
  done
  [ -n "$wid" ] && break
  sleep 1
  i=$((i+1))
done

if [ -n "$wid" ]; then
  DISPLAY=:98 xdotool windowmove "$wid" 0 0 2>/dev/null || true
  DISPLAY=:98 xdotool windowsize "$wid" 2640 1216 2>/dev/null || true
  DISPLAY=:98 xdotool windowactivate "$wid" 2>/dev/null || true
  echo "ANTIGRAVITY_WINDOW_ID=$wid"
  DISPLAY=:98 xdotool getwindowname "$wid" 2>/dev/null || true
  DISPLAY=:98 xdotool getwindowgeometry "$wid" 2>/dev/null || true
else
  echo "ANTIGRAVITY_WINDOW_ID=NONE"
fi
echo "WAITED_SECONDS=$i"
EOS
chmod 700 /root/start-antigravity-xvfb.sh

cat > /root/stop-antigravity-xvfb.sh <<'EOS'
#!/bin/sh
# Stop the Antigravity app and its dedicated :98/5901 stack (current namespace only).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
for p in $(ls /proc | grep -E '^[0-9]+$'); do
  cmd=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null) || continue
  case "$cmd" in
    *"/opt/antigravity-app/"*|*"Xvfb :98"*|*"rfbport 5901"*)
      kill "$p" 2>/dev/null || true
      ;;
  esac
done
EOS
chmod 700 /root/stop-antigravity-xvfb.sh

cat > /etc/systemd/system/antigravity-vnc.service <<'EOS'
[Unit]
Description=Antigravity App on Xvfb :98 with x11vnc 5901
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/root/start-antigravity-xvfb.sh
ExecStop=/root/stop-antigravity-xvfb.sh
TimeoutStartSec=90
KillMode=none

[Install]
WantedBy=multi-user.target
EOS

systemctl daemon-reload
systemctl enable antigravity-vnc.service
echo "ENABLED=$(systemctl is-enabled antigravity-vnc.service 2>&1)"
sh -n /root/start-antigravity-xvfb.sh && echo "START_SCRIPT_SYNTAX_OK"
sh -n /root/stop-antigravity-xvfb.sh && echo "STOP_SCRIPT_SYNTAX_OK"
ls -l /root/start-antigravity-xvfb.sh /root/stop-antigravity-xvfb.sh /etc/systemd/system/antigravity-vnc.service
