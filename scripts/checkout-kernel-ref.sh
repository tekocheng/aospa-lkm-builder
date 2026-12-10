#!/usr/bin/env bash
# Optionally check out specific AOSPA kernel (and modules/devicetrees) commits.
# Accepts either:
#   - a single kernel ref (short/full SHA, tag, or branch), e.g. "4512be1ce8"
#   - a full uname -r / vermagic / rev triple containing "<ksha>-m<msha>-d<dsha>",
#     e.g. "5.10.272-calcite-4512be1ce8-ma71cee43-d3c821dc3"
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KERNEL_REF_INPUT="$(trim "${KERNEL_REF:-}")"
if [[ -z "$KERNEL_REF_INPUT" ]]; then
  exit 0
fi

KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
MODULES_TREE="${MODULES_TREE:-$ROOT/kernel_platform/xiaomi/sm8450-modules}"
DT_TREE="${DT_TREE:-$ROOT/kernel_platform/xiaomi/sm8450-devicetrees}"

resolve_github_sha() {
  local gh_repo="$1" ref="$2"
  local -a auth_args=()
  local token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  if [[ -n "$token" ]]; then
    auth_args=(-H "Authorization: Bearer ${token}")
  fi
  curl -fsSL --retry 3 --retry-all-errors \
    -H "Accept: application/vnd.github+json" \
    "${auth_args[@]}" \
    "https://api.github.com/repos/${gh_repo}/commits/${ref}" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["sha"])'
}

checkout_repo_ref() {
  local dir="$1" gh_repo="$2" ref="$3" label="$4"
  local target_sha=""

  if [[ ! -d "$dir" ]]; then
    echo "Error: ${label} directory not found: ${dir}" >&2
    exit 1
  fi

  if target_sha="$(git -C "$dir" rev-parse --verify "${ref}^{commit}" 2>/dev/null)"; then
    git -C "$dir" checkout --detach --quiet "$target_sha"
    echo "Checked out ${label} @ ${target_sha} (local)"
    return 0
  fi

  if [[ "${GH_API_RESOLVE:-true}" == "true" ]]; then
    target_sha="$(resolve_github_sha "$gh_repo" "$ref" 2>/dev/null || true)"
  fi

  if [[ -n "$target_sha" ]]; then
    if ! git -C "$dir" fetch --depth=1 origin "$target_sha" 2>/dev/null; then
      git -C "$dir" fetch origin "$target_sha"
    fi
    git -C "$dir" checkout --detach --quiet "$target_sha"
  else
    if git -C "$dir" fetch --depth=1 origin "$ref" 2>/dev/null; then
      target_sha="$(git -C "$dir" rev-parse FETCH_HEAD)"
      git -C "$dir" checkout --detach --quiet "$target_sha"
    else
      if [[ -f "$(git -C "$dir" rev-parse --git-dir)/shallow" ]]; then
        git -C "$dir" fetch --unshallow origin
      else
        git -C "$dir" fetch origin
      fi
      target_sha="$(git -C "$dir" rev-parse --verify "${ref}^{commit}")"
      git -C "$dir" checkout --detach --quiet "$target_sha"
    fi
  fi

  echo "Checked out ${label} @ ${target_sha} (requested: ${ref})"
}

triple_re='([0-9a-fA-F]{7,40})-m([0-9a-fA-F]{7,40})-d([0-9a-fA-F]{7,40})'
if [[ "$KERNEL_REF_INPUT" =~ $triple_re ]]; then
  k_ref="${BASH_REMATCH[1]}"
  m_ref="${BASH_REMATCH[2]}"
  d_ref="${BASH_REMATCH[3]}"
  echo "Detected AOSPA revision triple: kernel=${k_ref}, modules=${m_ref}, dt=${d_ref}"
  checkout_repo_ref "$KERNEL_TREE" "aospa-shadedark/android_kernel_xiaomi_sm8450" "$k_ref" "kernel"
  checkout_repo_ref "$MODULES_TREE" "aospa-shadedark/android_kernel_xiaomi_sm8450-modules" "$m_ref" "modules"
  checkout_repo_ref "$DT_TREE" "aospa-shadedark/android_kernel_xiaomi_sm8450-devicetrees" "$d_ref" "devicetrees"
else
  checkout_repo_ref "$KERNEL_TREE" "aospa-shadedark/android_kernel_xiaomi_sm8450" "$KERNEL_REF_INPUT" "kernel"
fi
