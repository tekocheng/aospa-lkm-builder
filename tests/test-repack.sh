#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

python3 - "$tmp/upstream-nomount.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as zf:
    zf.writestr("module.prop", "id=nomount\nmetamodule=true\nname=NoMount\nversion=v2.3.1\nupdateJson=https://example.invalid/update.json\n")
    zf.writestr("customize.sh", "#!/system/bin/sh\nNM_REQUIRED_VER=22\necho ok\n")
    zi = zipfile.ZipInfo("bin/nm-arm64")
    zi.external_attr = 0o755 << 16
    zf.writestr(zi, b"ELF-NM")
    zf.writestr("lkm/nomount-android12-5.10.ko", b"GENERIC-GKI")
    zf.writestr("lkm/nomount-android15-6.6.ko", b"OTHER-GKI")
PY

printf '\0vermagic=5.10.226-android12-9-calcite-test SMP mod_unload aarch64\0' > "$tmp/custom-nomount.ko"
mkdir -p "$tmp/nm-src-ok" "$tmp/nm-src-old"
printf '#define NOMOUNT_BASE_VERSION "23"\n' > "$tmp/nm-src-ok/nomount.h"
printf '#define NOMOUNT_BASE_VERSION "21"\n' > "$tmp/nm-src-old/nomount.h"
: > "$tmp/env"

GITHUB_ENV="$tmp/env" NOMOUNT_KO="$tmp/custom-nomount.ko" OUT_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  UPSTREAM_ZIP="$tmp/upstream-nomount.zip" NOMOUNT_SRC_DIR="$tmp/nm-src-ok" \
  SOURCE_BRANCH=calcite NOMOUNT_TAG=v2.3.1 \
  LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP mod_unload aarch64' \
  bash scripts/repack-nomount.sh > /dev/null

grep -q '^NOMOUNT_KO_PATH=lkm/nomount-android12-5.10.ko$' "$tmp/env"
grep -q "^NOMOUNT_MODULE_ZIP=$tmp/NoMount-marble-calcite-v2.3.1.zip$" "$tmp/env"
grep -q '^NOMOUNT_ABI_VERSION=23$' "$tmp/env"
grep -q '^NOMOUNT_REQUIRED_ABI=22$' "$tmp/env"

# Incompatible older driver ABI must abort repack
if NOMOUNT_KO="$tmp/custom-nomount.ko" OUT_ZIP="$tmp/should-fail.zip" \
  UPSTREAM_ZIP="$tmp/upstream-nomount.zip" NOMOUNT_SRC_DIR="$tmp/nm-src-old" \
  SOURCE_BRANCH=calcite NOMOUNT_TAG=v2.3.1 \
  bash scripts/repack-nomount.sh 2>/dev/null; then
  echo "repack-nomount.sh must fail when driver ABI < NM_REQUIRED_VER" >&2
  exit 1
fi

python3 - "$tmp/NoMount-marble-calcite-v2.3.1.zip" "$tmp/custom-nomount.ko" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as zf:
    names = set(zf.namelist())
    assert "lkm/nomount-android12-5.10.ko" in names, names
    assert "lkm/nomount-android15-6.6.ko" not in names, names
    assert zf.read("lkm/nomount-android12-5.10.ko") == open(sys.argv[2], "rb").read()
    prop = zf.read("module.prop").decode()
    assert "updateJson=" not in prop, prop
    assert "version=v2.3.1 [marble-calcite]" in prop, prop
    nm_info = zf.getinfo("bin/nm-arm64")
    assert ((nm_info.external_attr >> 16) & 0o777) == 0o755
PY

echo "ok  repack-nomount.sh produces clean flashable ZIP and exports NOMOUNT_KO_PATH"
