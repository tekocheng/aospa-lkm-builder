#!/usr/bin/env bash
# Compile and validate KernelSU and/or NoMount LKM outputs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
CLANG_DIR="${CLANG_DIR:-clang-r596125}"
INCLUDE_KSU="${INCLUDE_KSU:-true}"
INCLUDE_NOMOUNT="${INCLUDE_NOMOUNT:-true}"
LOG_FILE="${LOG_FILE:-$ROOT/build-output.log}"

cd "$KERNEL_TREE"

clang_bin="$(realpath "../../clang/${CLANG_DIR}/bin")"
export PATH="${clang_bin}:${PATH}"
export INCLUDE_KSU INCLUDE_NOMOUNT CLANG_DIR

# Keep build output in a file: KernelSU prints "-- <name> version: <number>" while building.
./build.sh marble --only-lkm 2>&1 | tee "$LOG_FILE"

lkm_vermagic=""
if [[ "$INCLUDE_KSU" == "true" ]]; then
  ksu_version="$(grep -m1 -E '^-- .*SU[^:]* version: [0-9]+ *$' "$LOG_FILE" | sed -E 's/.* version: ([0-9]+) *$/\1/' || true)"
  append_github_env "KSU_VERSION" "$ksu_version"
  grep -q '^CONFIG_KSU=m$' out/.config
  test -s out/kernelsu.ko
  lkm_vermagic="$(vermagic_of out/kernelsu.ko)"
  echo "kernelsu.ko vermagic: ${lkm_vermagic:-unavailable}"
  file out/kernelsu.ko
fi

if [[ "$INCLUDE_NOMOUNT" == "true" ]]; then
  grep -q '^CONFIG_NOMOUNT=m$' out/.config
  test -s out/nomount.ko
  nomount_vermagic="$(vermagic_of out/nomount.ko)"
  echo "nomount.ko vermagic: ${nomount_vermagic:-unavailable}"
  if [[ -n "$lkm_vermagic" && -n "$nomount_vermagic" && "$lkm_vermagic" != "$nomount_vermagic" ]]; then
    echo "Vermagic mismatch between kernelsu.ko and nomount.ko!" >&2
    exit 1
  fi
  lkm_vermagic="${lkm_vermagic:-$nomount_vermagic}"
  file out/nomount.ko
fi

append_github_env "LKM_VERMAGIC" "$lkm_vermagic"
