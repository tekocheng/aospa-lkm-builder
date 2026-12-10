#!/usr/bin/env bash
# Cheap checks that run in seconds, so a typo does not cost a multi-hour build.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

bash_files=(
  scripts/*.sh
  scripts/lib/*.sh
  tests/*.sh
  android_kernel_xiaomi_sm8450/build.sh
)

echo "== Shell syntax"
for f in "${bash_files[@]}"; do
  bash -n "$f"
  echo "ok  $f"
done
sh -n android_kernel_xiaomi_sm8450/scripts/setlocalversion
echo "ok  android_kernel_xiaomi_sm8450/scripts/setlocalversion"

echo "== ShellCheck"
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -x -P "$PWD" -S warning "${bash_files[@]}"
  echo "ok  shellcheck (${#bash_files[@]} scripts)"
elif [[ "${CI:-}" == "true" ]]; then
  echo "Error: shellcheck is required in CI" >&2
  exit 1
else
  echo "skip shellcheck (not installed locally)"
fi

echo "== Config, manifest, and workflow YAML checks"
python3 tests/test-config.py

echo "== Unit tests"
for t in tests/test-*.sh; do
  bash "$t"
done

echo "All checks passed."
