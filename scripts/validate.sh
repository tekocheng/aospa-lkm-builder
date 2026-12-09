#!/usr/bin/env bash
# Cheap checks that run in seconds, so a typo does not cost a multi-hour build.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "== Shell syntax"
for f in scripts/*.sh android_kernel_xiaomi_sm8450/build.sh; do
  bash -n "$f"
  echo "ok  $f"
done
sh -n android_kernel_xiaomi_sm8450/scripts/setlocalversion
echo "ok  android_kernel_xiaomi_sm8450/scripts/setlocalversion"

echo "== Manifest, workflow files, and variant/branch tables"
python3 - <<'PY'
import json
import re
import sys
import xml.etree.ElementTree as ET

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is missing: install python3-yaml")

manifest_root = ET.parse("manifest.xml").getroot()
manifest_revisions = {p.attrib.get("revision") for p in manifest_root.findall("project")}
print("ok  manifest.xml")

for path in (
    ".github/workflows/build-lkm.yml",
    ".github/workflows/cleanup.yml",
    ".github/workflows/validate.yml",
    ".github/dependabot.yml",
    ".github/actions/setup-build/action.yml",
):
    yaml.safe_load(open(path))
    print("ok ", path)

wf = yaml.safe_load(open(".github/workflows/build-lkm.yml"))
on_block = wf.get(True) or wf.get("on")
inputs = on_block["workflow_dispatch"]["inputs"]
raw_options = inputs["ksu_variant"]["options"]
options = [o for o in raw_options if o != "All"]
ksu_only_options = [o for o in options if o != "NoMount-only"]
step = next(s for s in wf["jobs"]["build-ksu-lkm"]["steps"] if s.get("id") == "ksu")
blocks = re.split(r"(?m)^\s+([A-Za-z0-9._-]+)\)\s*$", step["run"])
cases = dict(zip(blocks[1::2], blocks[2::2]))
cases.pop("*", None)
errors = []
if set(options) != set(cases):
    errors.append(f"dropdown options {sorted(options)} do not match the case labels {sorted(cases)}")
for name, body in cases.items():
    if 'echo "artifact_name=' not in body:
        errors.append(f"variant {name} sets no artifact_name=")
    if name == "NoMount-only":
        if 'echo "include_ksu=false"' not in body:
            errors.append("NoMount-only must set include_ksu=false")
        continue
    if 'echo "include_ksu=true"' not in body:
        errors.append(f"variant {name} must set include_ksu=true")
    for field in ("repo", "branch", "apk"):
        if f'echo "{field}=' not in body:
            errors.append(f"variant {name} sets no {field}=")
    if 'echo "apk=https://' not in body:
        errors.append(f"variant {name} needs an https apk link")

if "All" in raw_options:
    prep_step = next(s for s in wf["jobs"]["prepare"]["steps"] if s.get("id") == "matrix")
    all_match = re.search(r"variants=(\[[^\]]+\])", prep_step["run"])
    if not all_match:
        errors.append("prepare job does not emit a JSON variants array for All")
    else:
        all_variants = json.loads(all_match.group(1))
        if all_variants != ksu_only_options:
            errors.append(f"prepare All variants {all_variants} do not match KernelSU options {ksu_only_options}")

branches = inputs["source_branch"]["options"]
default_branch = inputs["source_branch"]["default"]
if default_branch not in manifest_revisions:
    errors.append(f"default source_branch {default_branch!r} not found in manifest.xml revisions {sorted(manifest_revisions)}")
action = yaml.safe_load(open(".github/actions/setup-build/action.yml"))
sync_step = next(s for s in action["runs"]["steps"] if "sync AOSPA sources" in s.get("name", ""))
case_match = re.search(r"(?m)^\s*([a-z0-9|_-]+)\)\s*;;", sync_step["run"])
sed_match = re.search(r'revision=\\"\(([^)]+)\)\\"', sync_step["run"])
if not case_match or set(case_match.group(1).split("|")) != set(branches):
    errors.append(f"setup-build case branches do not match workflow source_branch options {branches}")
if not sed_match or set(sed_match.group(1).split("|")) != set(branches):
    errors.append(f"setup-build sed branches do not match workflow source_branch options {branches}")

if errors:
    sys.exit("\n".join(errors))
print("ok ", len(cases), "choices:", ", ".join(options))
print("ok ", len(branches), "branches:", ", ".join(branches))
PY

echo "== Repack NoMount, metadata, release prep, and Telegram tests"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Test repack-nomount.sh offline with a synthetic upstream ZIP
python3 - "$tmp/upstream-nomount.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as zf:
    zf.writestr("module.prop", "id=nomount\nmetamodule=true\nname=NoMount\nversion=v2.3.1\nupdateJson=https://example.invalid/update.json\n")
    zf.writestr("customize.sh", "#!/system/bin/sh\necho ok\n")
    zi = zipfile.ZipInfo("bin/nm-arm64")
    zi.external_attr = 0o755 << 16
    zf.writestr(zi, b"ELF-NM")
    zf.writestr("lkm/nomount-android12-5.10.ko", b"GENERIC-GKI")
    zf.writestr("lkm/nomount-android15-6.6.ko", b"OTHER-GKI")
PY
printf '\0vermagic=5.10.226-android12-9-calcite-test SMP mod_unload aarch64\0' > "$tmp/custom-nomount.ko"
NOMOUNT_KO="$tmp/custom-nomount.ko" OUT_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  UPSTREAM_ZIP="$tmp/upstream-nomount.zip" SOURCE_BRANCH=calcite NOMOUNT_TAG=v2.3.1 \
  LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP mod_unload aarch64' \
  bash scripts/repack-nomount.sh > /dev/null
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
echo "ok  repack-nomount.sh produces clean flashable ZIP with lkm/nomount-android12-5.10.ko"

# 2. Test write-build-info.sh (KernelSU-only and NoMount-only)
mkdir -p "$tmp/kernel/out"
printf '\0vermagic=5.10.226-android12-9-calcite-test SMP mod_unload aarch64\0' > "$tmp/kernel/out/kernelsu.ko"
cp "$tmp/custom-nomount.ko" "$tmp/kernel/out/nomount.ko"
printf 'CONFIG_KSU=m\nCONFIG_NOMOUNT=m\n' > "$tmp/kernel/out/.config"

KERNEL_TREE="$tmp/kernel" INFO="$tmp/build-info-ksu.txt" INCLUDE_KSU=true INCLUDE_NOMOUNT=false \
  SOURCE_BRANCH=calcite KSU_VARIANT=Demo KSU_REPO=example/ksu KSU_REF=0123456789abcdef KSU_VERSION=33757 \
  bash scripts/write-build-info.sh > /dev/null
grep -q 'Vermagic: 5.10.226-android12-9-calcite-test SMP mod_unload aarch64' "$tmp/build-info-ksu.txt"
grep -q 'SHA256: [0-9a-f]\{64\}' "$tmp/build-info-ksu.txt"
grep -q 'NoMount enabled: false' "$tmp/build-info-ksu.txt"
! grep -q 'nomount.ko:' "$tmp/build-info-ksu.txt"

KERNEL_TREE="$tmp/kernel" INFO="$tmp/build-info-nm.txt" INCLUDE_KSU=false INCLUDE_NOMOUNT=true \
  SOURCE_BRANCH=calcite NOMOUNT_TAG=v2.3.1 NOMOUNT_REF=fedcba9876543210 \
  NOMOUNT_MODULE_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
  bash scripts/write-build-info.sh > /dev/null
grep -q 'KernelSU enabled: false' "$tmp/build-info-nm.txt"
grep -q 'NoMount tag: v2.3.1' "$tmp/build-info-nm.txt"
grep -q 'NoMount-marble-calcite-v2.3.1.zip (flashable NoMount metamodule):' "$tmp/build-info-nm.txt"
! grep -q 'kernelsu.ko:' "$tmp/build-info-nm.txt"
echo "ok  write-build-info.sh records vermagic, sha256, NoMount module ZIP, and toggle states"

# 3. Test prepare-release.sh
mkdir -p "$tmp/artifacts/kernelsu-lkm-DemoA" "$tmp/artifacts/kernelsu-lkm-DemoB"
for v in DemoA DemoB; do
  cp "$tmp/kernel/out/kernelsu.ko" "$tmp/artifacts/kernelsu-lkm-$v/"
  cp "$tmp/NoMount-marble-calcite-v2.3.1.zip" "$tmp/artifacts/kernelsu-lkm-$v/"
  KERNEL_TREE="$tmp/kernel" INFO="$tmp/artifacts/kernelsu-lkm-$v/build-info.txt" \
    INCLUDE_KSU=true INCLUDE_NOMOUNT=true SOURCE_BRANCH=calcite KSU_VARIANT="$v" \
    KSU_REPO="example/$v" KSU_REF=0123456789abcdef KSU_VERSION=33757 \
    NOMOUNT_TAG=v2.3.1 NOMOUNT_REF=fedcba9876543210 \
    NOMOUNT_MODULE_ZIP="$tmp/NoMount-marble-calcite-v2.3.1.zip" \
    bash scripts/write-build-info.sh > /dev/null
done
ARTIFACTS_DIR="$tmp/artifacts" RELEASE_DIR="$tmp/release-assets" NOTES_FILE="$tmp/release-notes.md" \
  SOURCE_BRANCH=calcite RUN_NUMBER=99 RUN_URL=https://example.invalid/run \
  bash scripts/prepare-release.sh > /dev/null
test -s "$tmp/release-assets/NoMount-marble-calcite-v2.3.1.zip"
test -s "$tmp/release-assets/kernelsu-lkm-DemoA-calcite-r99.zip"
test -s "$tmp/release-assets/kernelsu-lkm-DemoB-calcite-r99.zip"
test -s "$tmp/release-assets/SHA256SUMS.txt"
grep -q 'DemoA' "$tmp/release-notes.md"
grep -q 'DemoB' "$tmp/release-notes.md"
grep -q 'NoMount-marble-calcite-v2.3.1.zip' "$tmp/release-notes.md"
(cd "$tmp/release-assets" && sha256sum -c SHA256SUMS.txt > /dev/null)
echo "ok  prepare-release.sh assembles deduplicated release assets, checksums, and notes"

# 4. Test notify-telegram.sh
mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args.txt"\ncat > /dev/null\n' "$tmp" > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
run_notify() {
  : > "$tmp/args.txt"
  PATH="$tmp/bin:$PATH" TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 SEND_ZIP="${SEND_ZIP:-false}" SOURCE_BRANCH=calcite \
    KSU_VARIANT="${KSU_VARIANT:-Demo}" RUN_NUMBER=1 RUN_URL=https://example.invalid/run \
    KSU_REF=0123456789abcdef0123456789abcdef01234567 NOMOUNT_REF=fedcba9876543210fedcba9876543210fedcba98 \
    APK_URL=https://example.invalid/app JOB_STATUS="$1" bash scripts/notify-telegram.sh > /dev/null
}
expect() { grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) is missing: $2" >&2; exit 1; }; }
reject() { ! grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) must not contain: $2" >&2; exit 1; }; }

run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'
expect success 'NoMount: fedcba987654'
reject success 'example.invalid/run'
expect success 'Modules only (kernelsu.ko and nomount.ko)'

KSU_VERSION=33757 NOMOUNT_TAG=v2.3.1 LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP aarch64' run_notify success
expect success 'Demo app: https://example.invalid/app (33757)'
expect success 'NoMount: v2.3.1 (fedcba987654)'
expect success 'Vermagic: 5.10.226-android12-9-calcite-test SMP aarch64'

INCLUDE_NOMOUNT=false run_notify success
reject no-nomount 'NoMount:'
expect no-nomount 'Module only (kernelsu.ko)'

printf 'dummyzipdata' > "$tmp/bundle.zip"
SEND_ZIP=true ZIP_PATH="$tmp/bundle.zip" NOMOUNT_ZIP_PATH="$tmp/NoMount-marble-calcite-v2.3.1.zip" NOMOUNT_TAG=v2.3.1 run_notify success
expect dual-upload "document=@$tmp/bundle.zip"
expect dual-upload "document=@$tmp/NoMount-marble-calcite-v2.3.1.zip"
expect dual-upload 'Flashable NoMount metamodule'

INCLUDE_KSU=false KSU_VARIANT=NoMount-only SEND_ZIP=true NOMOUNT_ZIP_PATH="$tmp/NoMount-marble-calcite-v2.3.1.zip" NOMOUNT_TAG=v2.3.1 run_notify success
expect nomount-only "document=@$tmp/NoMount-marble-calcite-v2.3.1.zip"
expect nomount-only 'Flashable NoMount metamodule ZIP'
reject nomount-only 'app: '

KSU_VERSION=abc run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'

SEND_ZIP=true ZIP_PATH="$tmp/bundle.zip" MAX_ZIP_BYTES=1 run_notify success
expect oversize 'too large for Telegram'
expect oversize 'example.invalid/run'

LKM_VERMAGIC='5.10.226-android12-9-calcite-test SMP aarch64' run_notify failure
expect failure 'example.invalid/run'
reject failure 'app: '
reject failure 'Vermagic:'
reject failure 'not a flashable kernel zip'
echo "ok  Telegram notifications verified across all modes"
echo "All checks passed."
