#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Prepare a fake kernel tree
ktree="$tmp/kernel"
mkdir -p "$ktree/drivers" "$ktree/out"

# 1. Test setup-ksu.sh with a custom fork folder name resolved via drivers/kernelsu symlink
cat > "$tmp/mock-ksu-setup.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p CustomForkSU/kernel
git -C CustomForkSU init -q
git -C CustomForkSU config user.name test
git -C CustomForkSU config user.email test@example.invalid
echo v1 > CustomForkSU/kernel/a.c
git -C CustomForkSU add . && git -C CustomForkSU commit -q -m "c1"
git -C CustomForkSU tag v1.0
echo v2 > CustomForkSU/kernel/a.c
git -C CustomForkSU add . && git -C CustomForkSU commit -q -m "c2"
if [[ "${1:-}" == "v1.0" ]]; then
  git -C CustomForkSU checkout -q v1.0
fi
ln -sfn ../CustomForkSU/kernel drivers/kernelsu
EOF
chmod +x "$tmp/mock-ksu-setup.sh"

: > "$tmp/env"
GITHUB_ENV="$tmp/env" KERNEL_TREE="$ktree" KSU_REPO=example/fork KSU_BRANCH=main \
  KSU_REF_OVERRIDE=v1.0 SETUP_SCRIPT_PATH="$tmp/mock-ksu-setup.sh" \
  bash scripts/setup-ksu.sh > /dev/null
expected_ksu="$(git -C "$ktree/CustomForkSU" rev-parse v1.0)"
grep -q "^KSU_REF=${expected_ksu}$" "$tmp/env"

# 2. Test setup-nomount.sh with tag detection
cat > "$tmp/mock-nm-setup.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
rm -rf NoMount
mkdir -p NoMount/kernel/src
git -C NoMount init -q
git -C NoMount config user.name test
git -C NoMount config user.email test@example.invalid
echo ok > NoMount/kernel/src/nomount.c
git -C NoMount add . && git -C NoMount commit -q -m "rel"
git -C NoMount tag v2.3.1
EOF
chmod +x "$tmp/mock-nm-setup.sh"

: > "$tmp/nm-env"
GITHUB_ENV="$tmp/nm-env" KERNEL_TREE="$ktree" SETUP_SCRIPT_PATH="$tmp/mock-nm-setup.sh" \
  bash scripts/setup-nomount.sh > /dev/null
expected_nm="$(git -C "$ktree/NoMount" rev-parse HEAD)"
grep -q "^NOMOUNT_REF=${expected_nm}$" "$tmp/nm-env"
grep -q '^NOMOUNT_TAG=v2.3.1$' "$tmp/nm-env"

# 3. Test stage-outputs.sh
printf '\0vermagic=5.10.226-calcite-test SMP aarch64\0' > "$ktree/out/kernelsu.ko"
printf '\0vermagic=5.10.226-calcite-test SMP aarch64\0' > "$ktree/out/nomount.ko"
printf 'CONFIG_KSU=m\nCONFIG_NOMOUNT=m\n' > "$ktree/out/.config"
printf 'zipbytes' > "$tmp/NoMount-marble-calcite-v2.3.1.zip"

KERNEL_TREE="$ktree" DIST_DIR="$tmp/dist" INFO_FILE="$tmp/build-info.txt" \
  INCLUDE_KSU=true INCLUDE_NOMOUNT=true SOURCE_BRANCH=calcite KSU_VARIANT=Demo \
  KSU_REPO=example/fork KSU_REF="$expected_ksu" NOMOUNT_REF="$expected_nm" NOMOUNT_TAG=v2.3.1 \
  NOMOUNT_MODULE_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  NOMOUNT_KO_PATH="lkm/nomount-android12-5.10.ko" \
  bash scripts/stage-outputs.sh > /dev/null

test -s "$tmp/dist/kernelsu.ko"
test -s "$tmp/dist/nomount.ko"
test -s "$tmp/dist/NoMount-marble-calcite-v2.3.1.zip"
test -s "$tmp/dist/build-info.txt"

echo "ok  setup-ksu.sh (symlink fork dir), setup-nomount.sh, and stage-outputs.sh verified"
