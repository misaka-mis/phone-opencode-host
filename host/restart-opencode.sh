#!/data/data/com.termux/files/usr/bin/sh
set -eu
base="$HOME/.phone-agent-host"

echo "== before =="
ps -ef | grep -E 'phone-agent-host/alpine|opencode serve' | grep -v grep || true

# 先杀 pidfile 记录的进程
if [ -s "$base/run/opencode.pid" ]; then
  kill -9 "$(cat "$base/run/opencode.pid")" 2>/dev/null || true
fi

# 再杀所有残留的 proot/opencode 进程
for p in $(ps -ef | grep -E 'phone-agent-host/alpine|opencode serve' | grep -v grep | awk '{print $2}'); do
  kill -9 "$p" 2>/dev/null || true
done

sleep 2
rm -f "$base/run/opencode.pid"

echo "== starting =="
"$base/control" start-opencode
sleep 1

echo "== after =="
ps -ef | grep -E 'phone-agent-host/alpine|opencode serve' | grep -v grep || true
