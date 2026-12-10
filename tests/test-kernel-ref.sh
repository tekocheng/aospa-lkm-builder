#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

make_repo() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.name test
  git -C "$dir" config user.email test@example.invalid
  echo c1 > "$dir/f.txt"
  git -C "$dir" add . && git -C "$dir" commit -q -m "c1"
  local first_sha
  first_sha="$(git -C "$dir" rev-parse HEAD)"
  echo c2 > "$dir/f.txt"
  git -C "$dir" add . && git -C "$dir" commit -q -m "c2"
  printf '%s' "$first_sha"
}

k_old="$(make_repo "$tmp/kernel")"
m_old="$(make_repo "$tmp/modules")"
d_old="$(make_repo "$tmp/dt")"

# 1. Test full uname -r triple override
triple="5.10.272-calcite-${k_old:0:10}-m${m_old:0:8}-d${d_old:0:8}"
GH_API_RESOLVE=false KERNEL_TREE="$tmp/kernel" MODULES_TREE="$tmp/modules" DT_TREE="$tmp/dt" \
  KERNEL_REF="$triple" bash scripts/checkout-kernel-ref.sh > /dev/null

[[ "$(git -C "$tmp/kernel" rev-parse HEAD)" == "$k_old" ]]
[[ "$(git -C "$tmp/modules" rev-parse HEAD)" == "$m_old" ]]
[[ "$(git -C "$tmp/dt" rev-parse HEAD)" == "$d_old" ]]

# 2. Test single short SHA override
k_head="$(git -C "$tmp/kernel" rev-parse master 2>/dev/null || git -C "$tmp/kernel" rev-parse main)"
GH_API_RESOLVE=false KERNEL_TREE="$tmp/kernel" MODULES_TREE="$tmp/modules" DT_TREE="$tmp/dt" \
  KERNEL_REF="${k_head:0:10}" bash scripts/checkout-kernel-ref.sh > /dev/null
[[ "$(git -C "$tmp/kernel" rev-parse HEAD)" == "$k_head" ]]

echo "ok  checkout-kernel-ref.sh verified for uname -r triples and single short SHAs"
