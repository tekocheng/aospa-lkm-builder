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

# KernelSU-only metadata
KERNEL_TREE="$tmp/kernel" INFO="$tmp/build-info-ksu.txt" INCLUDE_KSU=true INCLUDE_NOMOUNT=false \
  SOURCE_BRANCH=calcite KSU_VARIANT=Demo KSU_REPO=example/ksu KSU_REF=0123456789abcdef KSU_VERSION=33757 \
  bash scripts/write-build-info.sh > /dev/null
grep -q 'Vermagic: 5.10.226-android12-9-calcite-test SMP mod_unload aarch64' "$tmp/build-info-ksu.txt"
grep -q 'SHA256: [0-9a-f]\{64\}' "$tmp/build-info-ksu.txt"
grep -q 'NoMount enabled: false' "$tmp/build-info-ksu.txt"
! grep -q 'nomount.ko:' "$tmp/build-info-ksu.txt"

# NoMount-only metadata with repacked ZIP + NOMOUNT_KO_PATH
KERNEL_TREE="$tmp/kernel" INFO="$tmp/build-info-nm.txt" INCLUDE_KSU=false INCLUDE_NOMOUNT=true \
  SOURCE_BRANCH=calcite NOMOUNT_TAG=v2.3.1 NOMOUNT_REF=fedcba9876543210 \
  NOMOUNT_MODULE_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  NOMOUNT_KO_PATH="lkm/nomount-android12-5.10.ko" \
  bash scripts/write-build-info.sh > /dev/null
grep -q 'KernelSU enabled: false' "$tmp/build-info-nm.txt"
grep -q 'NoMount tag: v2.3.1' "$tmp/build-info-nm.txt"
grep -q 'NoMount-marble-calcite-v2.3.1.zip (flashable NoMount metamodule):' "$tmp/build-info-nm.txt"
grep -q 'Module LKM: lkm/nomount-android12-5.10.ko' "$tmp/build-info-nm.txt"
! grep -q 'kernelsu.ko:' "$tmp/build-info-nm.txt"

echo "ok  write-build-info.sh records vermagic, sha256, Module LKM path, and toggle states"
