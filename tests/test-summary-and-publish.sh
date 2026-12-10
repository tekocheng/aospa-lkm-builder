#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Test write-summary.sh on success
mkdir -p "$tmp/dist"
printf 'ko-data' > "$tmp/dist/kernelsu.ko"
: > "$tmp/summary-ok.md"
GITHUB_STEP_SUMMARY="$tmp/summary-ok.md" DIST_DIR="$tmp/dist" KERNEL_TREE="$tmp/nonexistent" \
  JOB_STATUS=success SOURCE_BRANCH=calcite KSU_VARIANT=KOWX712 RUN_NUMBER=42 \
  KSU_VERSION=32783 KSU_REF=cc15fe01543d KSU_MANAGER_PKG=com.kowx712.supermanager \
  KSU_MANAGER_HASH=484fcba6e6c43b1fb09700633bf2fb4758f13cb0 \
  LKM_VERMAGIC='5.10.272-calcite-test SMP aarch64' \
  NOMOUNT_TAG=v2.3.1 NOMOUNT_REF=dcd77d03e991 NOMOUNT_ABI_VERSION=23 NOMOUNT_REQUIRED_ABI=22 \
  NOMOUNT_KO_PATH='lkm/nomount-android12-5.10.ko' USE_CCACHE=true \
  bash scripts/write-summary.sh
grep -q 'Build Succeeded' "$tmp/summary-ok.md"
grep -q 'com.kowx712.supermanager' "$tmp/summary-ok.md"
grep -q 'v23' "$tmp/summary-ok.md"
grep -q 'kernelsu.ko' "$tmp/summary-ok.md"

# 2. Test write-summary.sh on failure + ERROR_EXCERPT extraction
printf 'CC drivers/foo.o\n\033[1;31mfatal error: linux/missing.h: No such file or directory\033[0m\nmake[2]: *** [scripts/Makefile.build:287] Error 1\n' > "$tmp/build.log"
: > "$tmp/summary-fail.md"
: > "$tmp/env-fail"
GITHUB_STEP_SUMMARY="$tmp/summary-fail.md" GITHUB_ENV="$tmp/env-fail" LOG_FILE="$tmp/build.log" \
  KERNEL_TREE="$tmp/nonexistent" JOB_STATUS=failure SOURCE_BRANCH=calcite KSU_VARIANT=BakaSU RUN_NUMBER=43 \
  bash scripts/write-summary.sh
grep -q 'Build Failed' "$tmp/summary-fail.md"
grep -q 'fatal error: linux/missing.h' "$tmp/summary-fail.md"
grep -q '^ERROR_EXCERPT=fatal error: linux/missing.h: No such file or directory$' "$tmp/env-fail"

# 3. Test publish-release.sh idempotency (create vs update)
mkdir -p "$tmp/bin" "$tmp/assets"
printf 'asset1' > "$tmp/assets/a.zip"
printf 'notes' > "$tmp/notes.md"
cat > "$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_GH_LOG"
if [[ "$1" == "release" && "$2" == "view" ]]; then
  [[ "${MOCK_RELEASE_EXISTS:-false}" == "true" ]] && exit 0
  exit 1
fi
exit 0
EOF
chmod +x "$tmp/bin/gh"

: > "$tmp/gh.log"
PATH="$tmp/bin:$PATH" MOCK_GH_LOG="$tmp/gh.log" MOCK_RELEASE_EXISTS=false \
  SOURCE_BRANCH=calcite KSU_VARIANT=All RUN_NUMBER=50 RELEASE_DIR="$tmp/assets" NOTES_FILE="$tmp/notes.md" \
  bash scripts/publish-release.sh > /dev/null
grep -q '^release create lkm-calcite-r50 ' "$tmp/gh.log"

: > "$tmp/gh.log"
PATH="$tmp/bin:$PATH" MOCK_GH_LOG="$tmp/gh.log" MOCK_RELEASE_EXISTS=true \
  SOURCE_BRANCH=calcite KSU_VARIANT=All RUN_NUMBER=50 RELEASE_DIR="$tmp/assets" NOTES_FILE="$tmp/notes.md" \
  bash scripts/publish-release.sh > /dev/null
grep -q '^release upload lkm-calcite-r50 ' "$tmp/gh.log"
grep -q '^release edit lkm-calcite-r50 ' "$tmp/gh.log"

echo "ok  write-summary.sh (success/failure/excerpt) and idempotent publish-release.sh verified"
