#!/data/data/com.termux/files/usr/bin/sh
set -eu
export HOME=/data/data/com.termux/files/home
export PATH=/data/data/com.termux/files/usr/bin:/system/bin
umask 077
base="$HOME/.phone-agent-host"
log="$base/log/phone-mcp-smoke.jsonl"
timeout 45 "$base/control" opencode --server http://${OPENCODE_HOST:-10.253.75.1}:49375 run \
  --archived --title '手机操作工具验收' --format json --model opencode/deepseek-v4.1-flash-free \
  '帮我打开手机的系统设置。打开后读一下屏幕，告诉我当前是哪一个应用。不要改任何设置。' </dev/null >"$log" 2>&1
node - "$log" <<'JS'
const fs = require('node:fs');
const events = fs.readFileSync(process.argv[2], 'utf8').split('\n').flatMap(line => {
  try { return [JSON.parse(line)]; } catch { return []; }
});
const tools = events.filter(event => event.type === 'tool_use').map(event => ({ name: event.part?.tool, status: event.part?.state?.status }));
const response = events.filter(event => event.type === 'text').map(event => event.part?.text ?? '').join(' ');
const opened = tools.some(tool => tool.name === 'phone_open_app' && tool.status !== 'error');
const read = tools.some(tool => tool.name === 'phone_screen' && tool.status !== 'error');
console.log(JSON.stringify({ tools, opened, read, confirmedSettings: /设置/.test(response) }));
if (!opened || !read || !/设置/.test(response)) process.exit(1);
JS
