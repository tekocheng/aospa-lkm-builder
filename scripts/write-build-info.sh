#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
INFO="${INFO:-$ROOT/build-info.txt}"
INCLUDE_KSU="${INCLUDE_KSU:-true}"
INCLUDE_NOMOUNT="${INCLUDE_NOMOUNT:-true}"

revision() {
  local path="$1"
  if git -C "$path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf '%s' "$(git -C "$path" rev-parse HEAD)"
  else
    printf '%s' "unavailable"
  fi
}

vermagic_of() {
  local ko="$1" val="" modinfo_bin=""
  if command -v modinfo >/dev/null 2>&1; then
    modinfo_bin="$(command -v modinfo)"
  elif [ -x /sbin/modinfo ]; then
    modinfo_bin="/sbin/modinfo"
  fi
  if [ -n "$modinfo_bin" ]; then
    val="$("$modinfo_bin" -F vermagic "$ko" 2>/dev/null | head -n1 || true)"
  fi
  if [ -z "$val" ] && command -v strings >/dev/null 2>&1; then
    val="$(strings "$ko" | grep -m1 '^vermagic=' | cut -d= -f2- || true)"
  fi
  printf '%s' "${val:-unavailable}"
}

sha256_of() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  else
    printf '%s' "unavailable"
  fi
}

{
  echo "Build metadata"
  echo "=============="
  echo "Target: marble"
  echo "AOSPA source branch: ${SOURCE_BRANCH:-unknown}"
  echo "Kernel source repository: aospa-shadedark/android_kernel_xiaomi_sm8450"
  echo "Device kernel repository: aospa-shadedark/android_device_xiaomi_marble-kernel"
  echo "Build type: ${BUILD_TYPE:-unknown}"
  echo "Workflow: ${GITHUB_WORKFLOW:-local}"
  echo "Run ID: ${GITHUB_RUN_ID:-local}"
  echo "Run attempt: ${GITHUB_RUN_ATTEMPT:-local}"
  echo "Commit: ${GITHUB_SHA:-unknown}"
  echo "Runner: ${RUNNER_OS:-unknown}"
  echo "Build UTC: $(date -u +'%Y-%m-%dT%H:%M:%SZ')"
  echo "Clang: ${CLANG_DIR:-unknown}"
  echo "KernelSU enabled: ${INCLUDE_KSU}"
  if [ "$INCLUDE_KSU" != "false" ]; then
    echo "KernelSU variant: ${KSU_VARIANT:-unknown}"
    echo "KernelSU repository: ${KSU_REPO:-unknown}"
    echo "KernelSU ref: ${KSU_REF:-unknown}"
    echo "KernelSU version: ${KSU_VERSION:-unknown}"
  fi
  echo "NoMount enabled: ${INCLUDE_NOMOUNT}"
  if [ "$INCLUDE_NOMOUNT" != "false" ]; then
    echo "NoMount repository: ${NOMOUNT_REPO:-maxsteeel/nomount}"
    [ -n "${NOMOUNT_TAG:-}" ] && echo "NoMount tag: ${NOMOUNT_TAG}"
    echo "NoMount ref: ${NOMOUNT_REF:-unknown}"
  fi
  echo
  manifest_rev="$(revision "$ROOT/.repo/manifests")"
  if [ "$manifest_rev" = "unavailable" ]; then
    manifest_rev="$(revision "$ROOT")"
  fi
  echo "Manifest repository: ${manifest_rev}"
  echo
  echo "Synced source revisions"
  echo "-----------------------"
  echo "Kernel: $(revision "$KERNEL_TREE")"
  echo "Device kernel: $(revision "$ROOT/device/xiaomi/marble-kernel")"
  echo "Build tools: $(revision "$ROOT/kernel_platform/build")"
  echo "Device trees: $(revision "$ROOT/kernel_platform/xiaomi/sm8450-devicetrees")"
  echo "Vendor modules: $(revision "$ROOT/kernel_platform/xiaomi/sm8450-modules")"
  echo
  echo "Built LKM outputs"
  echo "-----------------"
  modules=()
  if [ "$INCLUDE_KSU" != "false" ]; then
    modules+=(kernelsu.ko)
  fi
  if [ "$INCLUDE_NOMOUNT" != "false" ]; then
    modules+=(nomount.ko)
  fi
  for mod in "${modules[@]}"; do
    ko_path="$KERNEL_TREE/out/$mod"
    if [ -s "$ko_path" ]; then
      echo "${mod}:"
      echo "  Size: $(stat -c%s "$ko_path") bytes"
      echo "  Vermagic: $(vermagic_of "$ko_path")"
      echo "  SHA256: $(sha256_of "$ko_path")"
    else
      echo "${mod}: missing"
    fi
  done
  if [ "$INCLUDE_NOMOUNT" != "false" ] && [ -n "${NOMOUNT_MODULE_ZIP:-}" ] && [ -s "$NOMOUNT_MODULE_ZIP" ]; then
    echo "$(basename "$NOMOUNT_MODULE_ZIP") (flashable NoMount metamodule):"
    echo "  Size: $(stat -c%s "$NOMOUNT_MODULE_ZIP") bytes"
    echo "  SHA256: $(sha256_of "$NOMOUNT_MODULE_ZIP")"
  fi
  echo
  echo "Kernel configuration"
  echo "--------------------"
  if [ -f "$KERNEL_TREE/out/.config" ]; then
    grep -E '^(CONFIG_KSU|CONFIG_NOMOUNT|CONFIG_LTO_CLANG_FULL|CONFIG_LTO_NONE)=' "$KERNEL_TREE/out/.config" || true
  else
    echo "out/.config not found"
  fi
} > "$INFO"

if command -v repo >/dev/null 2>&1 && [ -d "$ROOT/.repo" ]; then
  (cd "$ROOT" && repo manifest -r -o "$ROOT/resolved-manifest.xml")
  echo "Wrote $ROOT/resolved-manifest.xml"
fi

echo "Wrote $INFO"
cat "$INFO"
