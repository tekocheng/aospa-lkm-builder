#!/usr/bin/env bash
# Fetch and apply NoMount into the synced kernel tree.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
NOMOUNT_REPO="${NOMOUNT_REPO:-maxsteeel/nomount}"
NOMOUNT_REF_OVERRIDE="${NOMOUNT_REF_OVERRIDE:-}"
SETUP_SCRIPT_PATH="${SETUP_SCRIPT_PATH:-}"

cd "$KERNEL_TREE"

nomount_override="$(trim "$NOMOUNT_REF_OVERRIDE")"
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
  if [[ -n "$nomount_override" ]]; then
    curl --fail --location --retry 5 --retry-all-errors \
      "https://raw.githubusercontent.com/${NOMOUNT_REPO}/${nomount_override}/kernel/setup.sh" \
      -o "$setup_script"
  else
    curl --fail --location --retry 5 --retry-all-errors \
      "https://raw.githubusercontent.com/${NOMOUNT_REPO}/HEAD/kernel/setup.sh" \
      -o "$setup_script"
  fi
fi

if [[ -n "$nomount_override" ]]; then
  bash "$setup_script" "$nomount_override"
else
  bash "$setup_script"
fi

nomount_ref="$(git -C NoMount rev-parse HEAD)"
nomount_tag="$(git -C NoMount describe --tags --exact-match 2>/dev/null || true)"
if [[ -n "$nomount_override" ]]; then
  verify_git_ref NoMount "$nomount_override" "nomount_ref"
fi

append_github_env "NOMOUNT_REF" "$nomount_ref"
append_github_env "NOMOUNT_TAG" "$nomount_tag"
echo "Selected ${NOMOUNT_REPO} @ ${nomount_tag:-HEAD} (${nomount_ref})"
