#!/data/data/com.termux/files/usr/bin/sh
set -eu
export HOME=/data/data/com.termux/files/home
export PATH=/data/data/com.termux/files/usr/bin:/system/bin
umask 077
base="$HOME/.phone-agent-host/opencode-home"
config="$base/.config/opencode/opencode.json"
secrets="$base/.secrets"
keypath="$secrets/opencode-console-ultra-key"
model=deepseek-v4.1-flash-ultra-fast
mkdir -p "$secrets"
chmod 700 "$secrets"

IFS= read -r secret
secret=$(printf '%s' "$secret" | tr -d '\r')
if ! printf '%s\n' "$secret" | grep -Eq '^oc_sk_[A-Za-z0-9_-]{20,200}$'; then
  echo 'Invalid OpenCode Console key format' >&2
  exit 1
fi

reply=$(mktemp "$secrets/verify.XXXXXX")
newkey=$(mktemp "$secrets/key.XXXXXX")
next=$(mktemp "$secrets/config.XXXXXX")
trap 'rm -f "$reply" "$newkey" "$next"' EXIT
printf '%s' "$secret" > "$newkey"

status=$(printf 'header = "Authorization: Bearer %s"\n' "$secret" | curl --config - \
  --proto '=https' --proxy http://127.0.0.1:7890 --max-time 30 --silent --show-error \
  -H 'Content-Type: application/json' \
  --data '{"model":"deepseek-v4.1-flash-ultra-fast","messages":[{"role":"user","content":"Reply OK only."}],"max_tokens":16,"stream":false}' \
  -o "$reply" -w '%{http_code}' 'https://opencode.ai/inference/openai/v1/chat/completions')
unset secret
default_model=yes
if [ "$status" != 200 ]; then
  printf 'OpenCode inference rejected the requested model (HTTP %s).\n' "$status" >&2
  node - "$reply" <<'JS'
const fs = require('node:fs');
try {
  const payload = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const e = payload.error ?? payload;
  const message = [e.code, e.type, e.message].filter(Boolean).join(' ').replace(/oc_sk_[A-Za-z0-9_-]+/g, '[redacted]');
  if (message) console.error(message.slice(0, 200));
} catch {}
JS
  if [ "$status" = 402 ] && grep -qi 'balance is empty' "$reply"; then
    default_model=no
  else
    exit 1
  fi
fi

node - "$reply" "$config" "$next" "$default_model" <<'JS'
const fs = require('node:fs');
const [reply, source, dest, makeDefault] = process.argv.slice(2);
const test = JSON.parse(fs.readFileSync(reply, 'utf8'));
if (makeDefault === 'yes' && !test.choices?.length) throw new Error('OpenCode returned no completion choice');
const cfg = JSON.parse(fs.readFileSync(source, 'utf8'));
if (!cfg.mcp?.servers?.phone) throw new Error('Expected the existing phone MCP configuration');
const provider = 'opencode-console';
const id = 'deepseek-v4.1-flash-ultra-fast';
cfg.providers ??= {};
const old = cfg.providers[provider] ?? {};
if (old.settings?.baseURL && old.settings.baseURL !== 'https://opencode.ai/inference/openai/v1') {
  throw new Error('The opencode-console name is already in use for a different endpoint');
}
cfg.providers[provider] = {
  ...old,
  name: 'OpenCode Console',
  package: '@opencode/ai/providers/openai-compatible',
  settings: { ...old.settings, baseURL: 'https://opencode.ai/inference/openai/v1', apiKey: '{file:/agent/.secrets/opencode-console-ultra-key}' },
  models: {
    ...old.models,
    [id]: {
      name: 'DeepSeek V4.1 Flash Ultra Fast',
      modelID: id,
      capabilities: { tools: true, input: ['text'], output: ['text'] },
      limit: { context: 1000000, output: 384000 },
      cost: { input: 1.2, output: 4.8, cacheRead: 0.024 },
    },
  },
};
if (makeDefault === 'yes') cfg.model = `${provider}/${id}`;
fs.writeFileSync(dest, JSON.stringify(cfg, null, 2) + '\n');
console.log(makeDefault === 'yes' ? 'Official Ultra Fast endpoint returned a completion.' : 'Ultra Fast is configured; inference needs API balance.');
JS

backup="$secrets/opencode-config-before-ultra-$(date +%Y%m%d-%H%M%S).json"
cp "$config" "$backup"
chmod 600 "$newkey" "$next"
mv "$newkey" "$keypath"
mv "$next" "$config"
printf 'Configured model: opencode-console/%s (default=%s)\n' "$model" "$default_model"
