#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/snap1.json" <<'EOF'
{
  "aospa_kernel": "1111111111111111111111111111111111111111",
  "aospa_modules": "2222222222222222222222222222222222222222",
  "aospa_devicetrees": "3333333333333333333333333333333333333333",
  "nomount": {"tag": "v2.3.1", "sha": "4444444444444444444444444444444444444444"},
  "variants": {
    "KernelSU-Official": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "KOWX712": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  }
}
EOF

cat > "$tmp/snap2.json" <<'EOF'
{
  "aospa_kernel": "9999999999999999999999999999999999999999",
  "aospa_modules": "2222222222222222222222222222222222222222",
  "aospa_devicetrees": "3333333333333333333333333333333333333333",
  "nomount": {"tag": "v2.3.2", "sha": "5555555555555555555555555555555555555555"},
  "variants": {
    "KernelSU-Official": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "KOWX712": "cccccccccccccccccccccccccccccccccccccccc"
  }
}
EOF

# 1. Baseline run (no previous state)
: > "$tmp/out1"
GITHUB_OUTPUT="$tmp/out1" GITHUB_STEP_SUMMARY="$tmp/sum1.md" \
  STATE_FILE="$tmp/state.json" MESSAGE_FILE="$tmp/msg1.txt" MOCK_CURRENT_JSON="$tmp/snap1.json" \
  SOURCE_BRANCH=calcite bash scripts/check-updates.sh > /dev/null
grep -q '^has_updates=false$' "$tmp/out1"
grep -q '^is_initial=true$' "$tmp/out1"
grep -q 'baseline' "$tmp/msg1.txt"

# 2. Unchanged run
: > "$tmp/out2"
GITHUB_OUTPUT="$tmp/out2" STATE_FILE="$tmp/state.json" MESSAGE_FILE="$tmp/msg2.txt" \
  MOCK_CURRENT_JSON="$tmp/snap1.json" SOURCE_BRANCH=calcite bash scripts/check-updates.sh > /dev/null
grep -q '^has_updates=false$' "$tmp/out2"
grep -q '^is_initial=false$' "$tmp/out2"
grep -q 'No upstream updates' "$tmp/msg2.txt"

# 3. Updated run (kernel + NoMount + KOWX712)
: > "$tmp/out3"
GITHUB_OUTPUT="$tmp/out3" GITHUB_STEP_SUMMARY="$tmp/sum3.md" \
  STATE_FILE="$tmp/state.json" MESSAGE_FILE="$tmp/msg3.txt" MOCK_CURRENT_JSON="$tmp/snap2.json" \
  SOURCE_BRANCH=calcite bash scripts/check-updates.sh > /dev/null
grep -q '^has_updates=true$' "$tmp/out3"
grep -q '^change_count=3$' "$tmp/out3"
grep -q 'AOSPA kernel (calcite): 1111111111 -> 9999999999' "$tmp/msg3.txt"
grep -q 'NoMount release: v2.3.1 (4444444444) -> v2.3.2 (5555555555)' "$tmp/msg3.txt"
grep -q 'KernelSU (KOWX712): bbbbbbbbbb -> cccccccccc' "$tmp/msg3.txt"
grep -q '🆕 updated' "$tmp/sum3.md"

# 4. send-telegram-text.sh smoke test with mock curl
mkdir -p "$tmp/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/curl.txt"\ncat > /dev/null\n' "$tmp" > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
PATH="$tmp/bin:$PATH" TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 MESSAGE_FILE="$tmp/msg3.txt" \
  bash scripts/send-telegram-text.sh > /dev/null
grep -q 'v2.3.2' "$tmp/curl.txt"

echo "ok  check-updates.sh and send-telegram-text.sh verified across baseline, unchanged, and updated states"
