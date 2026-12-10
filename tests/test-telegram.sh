#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args.txt"\ncat > /dev/null\n' "$tmp" > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"

run_notify() {
  : > "$tmp/args.txt"
  PATH="$tmp/bin:$PATH" TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 SEND_ZIP="${SEND_ZIP:-false}" SOURCE_BRANCH=calcite \
    KSU_VARIANT="${KSU_VARIANT:-Demo}" RUN_NUMBER=1 RUN_URL=https://example.invalid/run \
    KSU_REF=0123456789abcdef0123456789abcdef01234567 NOMOUNT_REF=fedcba9876543210fedcba9876543210fedcba98 \
    APK_URL=https://example.invalid/app JOB_STATUS="$1" bash scripts/notify-telegram.sh > /dev/null
}
expect() { grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) is missing: $2" >&2; exit 1; }; }
reject() { ! grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) must not contain: $2" >&2; exit 1; }; }

run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'
expect success 'NoMount: fedcba987654'
reject success 'example.invalid/run'
expect success 'Modules only (kernelsu.ko and nomount.ko)'

KSU_VERSION=33757 NOMOUNT_TAG=v2.3.1 LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP aarch64' run_notify success
expect success 'Demo app: https://example.invalid/app (33757)'
expect success 'NoMount: v2.3.1 (fedcba987654)'
expect success 'Vermagic: 5.10.226-android12-9-calcite-test SMP aarch64'

INCLUDE_NOMOUNT=false run_notify success
reject no-nomount 'NoMount:'
expect no-nomount 'Module only (kernelsu.ko)'

printf 'dummyzipdata' > "$tmp/bundle.zip"
printf 'dummynomount' > "$tmp/NoMount-marble-calcite-v2.3.1.zip"
SEND_ZIP=true ZIP_PATH="$tmp/bundle.zip" NOMOUNT_ZIP_PATH="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  NOMOUNT_TAG=v2.3.1 NOMOUNT_KO_PATH="lkm/nomount-android13-5.15.ko" run_notify success
expect dual-upload "document=@$tmp/bundle.zip"
expect dual-upload "document=@$tmp/NoMount-marble-calcite-v2.3.1.zip"
expect dual-upload 'Flashable NoMount metamodule'
expect dual-upload 'lkm/nomount-android13-5.15.ko'

INCLUDE_KSU=false KSU_VARIANT=NoMount-only SEND_ZIP=true NOMOUNT_ZIP_PATH="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  NOMOUNT_TAG=v2.3.1 NOMOUNT_KO_PATH="lkm/nomount-android12-5.10.ko" run_notify success
expect nomount-only "document=@$tmp/NoMount-marble-calcite-v2.3.1.zip"
expect nomount-only 'Flashable NoMount metamodule ZIP'
expect nomount-only 'lkm/nomount-android12-5.10.ko'
reject nomount-only 'app: '

KSU_VERSION=abc run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'

SEND_ZIP=true ZIP_PATH="$tmp/bundle.zip" MAX_ZIP_BYTES=1 run_notify success
expect oversize 'too large for Telegram'
expect oversize 'example.invalid/run'

LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP aarch64' ERROR_EXCERPT='fatal error: ksu.h not found' run_notify failure
expect failure 'example.invalid/run'
expect failure 'Error: fatal error: ksu.h not found'
reject failure 'app: '
reject failure 'Vermagic:'
reject failure 'not a flashable kernel zip'

echo "ok  notify-telegram.sh verified across all modes"
