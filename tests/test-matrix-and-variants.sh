#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. prepare-matrix.sh valid cases
: > "$tmp/out"
GITHUB_OUTPUT="$tmp/out" KSU_VARIANT=All INCLUDE_NOMOUNT=true KSU_REF="" bash scripts/prepare-matrix.sh > /dev/null
grep -q '^variants=\["KernelSU-Official","KOWX712","BakaSU","SukiSU-Nova","KernelSU-Next"\]$' "$tmp/out"

: > "$tmp/out"
GITHUB_OUTPUT="$tmp/out" KSU_VARIANT=NoMount-only INCLUDE_NOMOUNT=true KSU_REF="" bash scripts/prepare-matrix.sh > /dev/null
grep -q '^variants=\["NoMount-only"\]$' "$tmp/out"

: > "$tmp/out"
GITHUB_OUTPUT="$tmp/out" KSU_VARIANT=BakaSU INCLUDE_NOMOUNT=false KSU_REF="abc1234" bash scripts/prepare-matrix.sh > /dev/null
grep -q '^variants=\["BakaSU"\]$' "$tmp/out"

# 2. prepare-matrix.sh invalid combinations must fail fast
if KSU_VARIANT=All KSU_REF="abc1234" INCLUDE_NOMOUNT=true bash scripts/prepare-matrix.sh 2>/dev/null; then
  echo "prepare-matrix.sh must reject All + ksu_ref" >&2
  exit 1
fi
if KSU_VARIANT=NoMount-only INCLUDE_NOMOUNT=false bash scripts/prepare-matrix.sh 2>/dev/null; then
  echo "prepare-matrix.sh must reject NoMount-only + include_nomount=false" >&2
  exit 1
fi
if KSU_VARIANT=NoMount-only INCLUDE_NOMOUNT=true KSU_REF="abc" bash scripts/prepare-matrix.sh 2>/dev/null; then
  echo "prepare-matrix.sh must reject NoMount-only + ksu_ref" >&2
  exit 1
fi

# 3. resolve-variant.sh
: > "$tmp/out"
GITHUB_OUTPUT="$tmp/out" KSU_VARIANT=KernelSU-Official bash scripts/resolve-variant.sh > /dev/null
grep -q '^include_ksu=true$' "$tmp/out"
grep -q '^artifact_name=kernelsu-lkm-KernelSU-Official$' "$tmp/out"
grep -q '^repo=tiann/KernelSU$' "$tmp/out"
grep -q '^branch=main$' "$tmp/out"
grep -q '^apk=https://' "$tmp/out"

: > "$tmp/out"
GITHUB_OUTPUT="$tmp/out" KSU_VARIANT=NoMount-only bash scripts/resolve-variant.sh > /dev/null
grep -q '^include_ksu=false$' "$tmp/out"
grep -q '^artifact_name=nomount-lkm-marble$' "$tmp/out"

if KSU_VARIANT=UnknownVariant bash scripts/resolve-variant.sh 2>/dev/null; then
  echo "resolve-variant.sh must reject unknown variant" >&2
  exit 1
fi

echo "ok  prepare-matrix.sh and resolve-variant.sh verified across valid and invalid inputs"
