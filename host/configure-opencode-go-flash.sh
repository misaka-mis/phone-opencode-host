#!/data/data/com.termux/files/usr/bin/sh
set -eu
export HOME=/data/data/com.termux/files/home
export PATH=/data/data/com.termux/files/usr/bin:/system/bin
umask 077
base="$HOME/.phone-agent-host/opencode-home"
config="$base/.config/opencode/opencode.json"
secrets="$base/.secrets"
result=$(mktemp "$secrets/go-probe.XXXXXX")
trap 'rm -f "$result"' EXIT
printf 'header = "Authorization: Bearer %s"\n' "$(cat "$secrets/opencode-console-ultra-key")" | curl --config - \
  --proto '=https' --proxy http://127.0.0.1:7890 --max-time 10 -fsS \
  -o /dev/null 'https://opencode.ai/inference/go/v1/usage'
printf 'header = "Authorization: Bearer %s"\n' "$(cat "$secrets/opencode-console-ultra-key")" | curl --config - \
  --proto '=https' --proxy http://127.0.0.1:7890 --max-time 10 -fsS \
  -o "$result" 'https://opencode.ai/inference/go/v1/models'
node - "$result" "$config" <<'JS'
const fs = require('node:fs');
const [result, config] = process.argv.slice(2);
const reply = JSON.parse(fs.readFileSync(result, 'utf8'));
if (!JSON.stringify(reply).includes('"deepseek-v4.1-flash"')) throw Error('Go catalog does not include requested Flash model');
const cfg = JSON.parse(fs.readFileSync(config, 'utf8'));
cfg.providers ??= {};
const previous = cfg.providers['opencode-go'] ?? {};
const id = 'deepseek-v4.1-flash';
cfg.providers['opencode-go'] = {
  ...previous, name: 'OpenCode Go', package: '@opencode/ai/providers/openai-compatible',
  settings: { ...previous.settings, baseURL: 'https://opencode.ai/inference/go/openai/v1', apiKey: '{file:/agent/.secrets/opencode-console-ultra-key}' },
  models: { ...previous.models, [id]: { ...previous.models?.[id], name: 'DeepSeek V4.1 Flash', modelID: id, capabilities: { tools: true, input: ['text'], output: ['text'] } } },
};
cfg.model = `opencode-go/${id}`;
const next = config + '.go-next';
fs.copyFileSync(config, config + '.before-go.bak');
fs.writeFileSync(next, JSON.stringify(cfg, null, 2) + '\n', { mode: 0o600 });
fs.renameSync(next, config);
console.log('Go subscription and model listing verified; default:', cfg.model);
JS
