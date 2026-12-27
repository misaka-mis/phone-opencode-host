#!/data/data/com.termux/files/usr/bin/sh
set -eu
export HOME=/data/data/com.termux/files/home
export PATH=/data/data/com.termux/files/usr/bin:/system/bin
umask 077
base="$HOME/.phone-agent-host"
testfile=$(mktemp "$base/workspace/opencode-pkx-smoke-XXXXXXXX.txt")
output=$(mktemp "$base/log/opencode-smoke-XXXXXXXX.jsonl")
trap 'rm -f "$testfile"' EXIT
marker="PKX110-$(od -An -v -N8 -tx1 /dev/urandom | tr -d ' \n')"
printf '%s\n' "$marker" > "$testfile"
prompt="请只用读取工具读取 /workspace/$(basename "$testfile")，并逐字返回文件里的唯一一行。不要改写或读取其他文件。"
if timeout 35 "$base/control" opencode --server http://${OPENCODE_HOST:-10.253.75.1}:49375 run \
    --session "$1" --model opencode/deepseek-v4.1-flash-free --format json "$prompt" </dev/null >"$output" 2>&1 &&
    grep -Fq "$marker" "$output"; then
    printf '%s\n' 'Free model returned the marker from the phone-only workspace.'
else
    grep -oiE 'could not resolve|timed out|failed to fetch|401 unauthorized|403 forbidden|429 too many requests|provider[^" ]{0,50}error|certificate[^" ]{0,50}error' "$output" | head -8 || true
    printf '%s\n' 'Live model check did not return the workspace marker.'
    exit 1
fi
