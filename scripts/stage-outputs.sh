#!/usr/bin/env bash
# Generate build-info.txt / resolved-manifest.xml and stage final outputs into lkm-dist/.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
DIST_DIR="${DIST_DIR:-$ROOT/lkm-dist}"
INFO_FILE="${INFO_FILE:-$ROOT/build-info.txt}"
INCLUDE_KSU="${INCLUDE_KSU:-true}"
INCLUDE_NOMOUNT="${INCLUDE_NOMOUNT:-true}"
NOMOUNT_MODULE_ZIP="${NOMOUNT_MODULE_ZIP:-}"

INFO="$INFO_FILE" bash "$SCRIPT_DIR/write-build-info.sh"

if [[ "$INCLUDE_KSU" == "true" ]]; then
  grep -q "KernelSU ref: ${KSU_REF:-unknown}" "$INFO_FILE"
else
  grep -q "NoMount ref: ${NOMOUNT_REF:-unknown}" "$INFO_FILE"
fi

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
cp "$INFO_FILE" "$DIST_DIR/build-info.txt"
if [[ -s "$ROOT/resolved-manifest.xml" ]]; then
  cp "$ROOT/resolved-manifest.xml" "$DIST_DIR/"
fi
if [[ "$INCLUDE_KSU" == "true" ]]; then
  cp "$KERNEL_TREE/out/kernelsu.ko" "$DIST_DIR/"
fi
if [[ "$INCLUDE_NOMOUNT" == "true" ]]; then
  cp "$KERNEL_TREE/out/nomount.ko" "$DIST_DIR/"
  cp "$NOMOUNT_MODULE_ZIP" "$DIST_DIR/"
fi

ls -lh "$DIST_DIR/"
