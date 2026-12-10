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
USE_CCACHE="${USE_CCACHE:-false}"
DEBUG_MODE="${DEBUG_MODE:-false}"
LOG_FILE="${LOG_FILE:-$ROOT/build-output.log}"

cd "$KERNEL_TREE"

clang_bin="$(realpath "../../clang/${CLANG_DIR}/bin")"
export PATH="${clang_bin}:${PATH}"
export INCLUDE_KSU INCLUDE_NOMOUNT USE_CCACHE CLANG_DIR

if [[ "$DEBUG_MODE" == "true" ]]; then
  echo "== Debug environment =="
  clang --version | head -n1 || true
  echo "INCLUDE_KSU=${INCLUDE_KSU} INCLUDE_NOMOUNT=${INCLUDE_NOMOUNT} USE_CCACHE=${USE_CCACHE}"
fi

# Keep build output in a file: KernelSU prints version & manager metadata while building.
./build.sh marble --only-lkm 2>&1 | tee "$LOG_FILE"

dump_modinfo() {
  local ko="$1" modinfo_bin=""
  if command -v modinfo >/dev/null 2>&1; then
    modinfo_bin="$(command -v modinfo)"
  elif [[ -x /sbin/modinfo ]]; then
    modinfo_bin="/sbin/modinfo"
  fi
  if [[ -n "$modinfo_bin" ]]; then
    echo "== modinfo ${ko} =="
    "$modinfo_bin" "$ko" || true
  fi
}

lkm_vermagic=""
if [[ "$INCLUDE_KSU" == "true" ]]; then
  ksu_version="$(grep -m1 -E '^-- .*SU[^:]* version: [0-9]+ *$' "$LOG_FILE" | sed -E 's/.* version: ([0-9]+) *$/\1/' || true)"
  ksu_mgr_pkg="$(grep -m1 -E '^-- .*Manager package name: .+' "$LOG_FILE" | sed -E 's/.*Manager package name: *([^ ]+) *$/\1/' || true)"
  ksu_mgr_hash="$(grep -m1 -E '^-- .*Manager signature hash: [0-9a-fA-F]+' "$LOG_FILE" | sed -E 's/.*Manager signature hash: *([0-9a-fA-F]+) *$/\1/' || true)"
  append_github_env "KSU_VERSION" "$ksu_version"
  append_github_env "KSU_MANAGER_PKG" "$ksu_mgr_pkg"
  append_github_env "KSU_MANAGER_HASH" "$ksu_mgr_hash"

  grep -q '^CONFIG_KSU=m$' out/.config
  test -s out/kernelsu.ko
  lkm_vermagic="$(vermagic_of out/kernelsu.ko)"
  echo "kernelsu.ko vermagic: ${lkm_vermagic:-unavailable}"
  file out/kernelsu.ko
  [[ "$DEBUG_MODE" == "true" ]] && dump_modinfo out/kernelsu.ko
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
  [[ "$DEBUG_MODE" == "true" ]] && dump_modinfo out/nomount.ko
fi

if [[ "$DEBUG_MODE" == "true" ]]; then
  ls -lh out/*.ko
fi

if [[ "$USE_CCACHE" == "true" ]] && command -v ccache >/dev/null 2>&1; then
  echo "== ccache statistics =="
  ccache --show-stats || true
fi

append_github_env "LKM_VERMAGIC" "$lkm_vermagic"
