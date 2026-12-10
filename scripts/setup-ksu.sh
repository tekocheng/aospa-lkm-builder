#!/usr/bin/env bash
# Fetch and apply the selected KernelSU variant into the synced kernel tree.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
KSU_REPO="${KSU_REPO:-}"
KSU_BRANCH="${KSU_BRANCH:-}"
KSU_REF_OVERRIDE="${KSU_REF_OVERRIDE:-}"
SETUP_SCRIPT_PATH="${SETUP_SCRIPT_PATH:-}"

if [[ -z "$KSU_REPO" || -z "$KSU_BRANCH" ]]; then
  echo "Error: KSU_REPO and KSU_BRANCH must be set" >&2
  exit 1
fi

cd "$KERNEL_TREE"

# AOSPA source already ships a KernelSU directory that is not its own git repo.
# Upstream setup scripts reuse it, causing git commands to run inside the kernel repo.
rm -rf KernelSU KernelSU-Next

ksu_override="$(trim "$KSU_REF_OVERRIDE")"
target_ref="${ksu_override:-$KSU_BRANCH}"

setup_script=""
cleanup() {
  if [[ -n "$setup_script" && -z "$SETUP_SCRIPT_PATH" ]]; then
    rm -f "$setup_script"
  fi
}
trap cleanup EXIT

if [[ -n "$SETUP_SCRIPT_PATH" ]]; then
  setup_script="$SETUP_SCRIPT_PATH"
else
  setup_script="$(mktemp)"
  curl --fail --location --retry 5 --retry-all-errors \
    "https://raw.githubusercontent.com/${KSU_REPO}/${target_ref}/kernel/setup.sh" \
    -o "$setup_script"
fi
bash "$setup_script" "$target_ref"

# Detect the checked-out KernelSU repo dynamically from the drivers/kernelsu symlink first,
# so forks that use a custom folder name are still resolved cleanly.
ksu_dir=""
for link in drivers/kernelsu common/drivers/kernelsu; do
  if [[ -L "$link" ]]; then
    target="$(realpath "$link" 2>/dev/null || true)"
    if [[ -n "$target" && -d "$target" ]]; then
      candidate="$(dirname "$target")"
      if git -C "$candidate" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        ksu_dir="$candidate"
        break
      fi
    fi
  fi
done
if [[ -z "$ksu_dir" ]]; then
  for d in KernelSU KernelSU-Next; do
    if [[ -d "$d/kernel" ]]; then
      ksu_dir="$d"
      break
    fi
  done
fi
if [[ -z "$ksu_dir" ]]; then
  echo "Error: KernelSU directory not found after running setup.sh" >&2
  exit 1
fi

ksu_ref="$(git -C "$ksu_dir" rev-parse HEAD)"
if [[ -n "$ksu_override" ]]; then
  verify_git_ref "$ksu_dir" "$ksu_override" "ksu_ref"
fi

append_github_env "KSU_REF" "$ksu_ref"
echo "Selected ${KSU_REPO} @ ${target_ref} (${ksu_ref}) in ${ksu_dir}"
