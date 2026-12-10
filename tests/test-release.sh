#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/kernel/out"
printf '\0vermagic=5.10.226-android12-9-calcite-test SMP mod_unload aarch64\0' > "$tmp/kernel/out/kernelsu.ko"
printf '\0vermagic=5.10.226-android12-9-calcite-test SMP mod_unload aarch64\0' > "$tmp/kernel/out/nomount.ko"
printf 'CONFIG_KSU=m\nCONFIG_NOMOUNT=m\n' > "$tmp/kernel/out/.config"
printf 'dummy-module-zip' > "$tmp/NoMount-marble-calcite-v2.3.1.zip"

mkdir -p "$tmp/artifacts/kernelsu-lkm-DemoA" "$tmp/artifacts/kernelsu-lkm-DemoB"
for v in DemoA DemoB; do
  cp "$tmp/kernel/out/kernelsu.ko" "$tmp/artifacts/kernelsu-lkm-$v/"
  cp "$tmp/NoMount-marble-calcite-v2.3.1.zip" "$tmp/artifacts/kernelsu-lkm-$v/"
  KERNEL_TREE="$tmp/kernel" INFO="$tmp/artifacts/kernelsu-lkm-$v/build-info.txt" \
    INCLUDE_KSU=true INCLUDE_NOMOUNT=true SOURCE_BRANCH=calcite KSU_VARIANT="$v" \
    KSU_REPO="example/$v" KSU_REF=0123456789abcdef KSU_VERSION=33757 \
    NOMOUNT_TAG=v2.3.1 NOMOUNT_REF=fedcba9876543210 \
    NOMOUNT_MODULE_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
    NOMOUNT_KO_PATH="lkm/nomount-android13-5.15.ko" \
    bash scripts/write-build-info.sh > /dev/null
done

ARTIFACTS_DIR="$tmp/artifacts" RELEASE_DIR="$tmp/release-assets" NOTES_FILE="$tmp/release-notes.md" \
  SOURCE_BRANCH=calcite RUN_NUMBER=99 RUN_URL=https://example.invalid/run \
  bash scripts/prepare-release.sh > /dev/null

test -s "$tmp/release-assets/NoMount-marble-calcite-v2.3.1.zip"
test -s "$tmp/release-assets/kernelsu-lkm-DemoA-calcite-r99.zip"
test -s "$tmp/release-assets/kernelsu-lkm-DemoB-calcite-r99.zip"
test -s "$tmp/release-assets/SHA256SUMS.txt"
grep -q 'DemoA' "$tmp/release-notes.md"
grep -q 'DemoB' "$tmp/release-notes.md"
grep -q 'NoMount-marble-calcite-v2.3.1.zip' "$tmp/release-notes.md"
grep -q 'lkm/nomount-android13-5.15.ko' "$tmp/release-notes.md"
(cd "$tmp/release-assets" && sha256sum -c SHA256SUMS.txt > /dev/null)

echo "ok  prepare-release.sh deduplicates assets, reads dynamic Module LKM path, and verifies SHA256SUMS"
