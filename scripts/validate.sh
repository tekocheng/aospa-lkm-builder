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
step = next(s for s in wf["jobs"]["build-ksu-lkm"]["steps"] if s.get("id") == "ksu")
blocks = re.split(r"(?m)^\s+([A-Za-z0-9._-]+)\)\s*$", step["run"])
cases = dict(zip(blocks[1::2], blocks[2::2]))
cases.pop("*", None)
errors = []
if set(options) != set(cases):
    errors.append(f"dropdown options {sorted(options)} do not match the case labels {sorted(cases)}")
for name, body in cases.items():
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
        if all_variants != options:
            errors.append(f"prepare All variants {all_variants} do not match dropdown options {options}")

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
print("ok ", len(cases), "variants:", ", ".join(options))
print("ok ", len(branches), "branches:", ", ".join(branches))
PY

echo "== Build metadata and Telegram message"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/kernel/out"
printf '\0vermagic=5.10.226-calcite-test SMP mod_unload aarch64\0' > "$tmp/kernel/out/kernelsu.ko"
printf 'CONFIG_KSU=m\n' > "$tmp/kernel/out/.config"
KERNEL_TREE="$tmp/kernel" INFO="$tmp/build-info.txt" INCLUDE_NOMOUNT=false \
  SOURCE_BRANCH=calcite KSU_VARIANT=Demo KSU_REPO=example/ksu KSU_REF=0123456789abcdef KSU_VERSION=33757 \
  bash scripts/write-build-info.sh > /dev/null
grep -q 'Vermagic: 5.10.226-calcite-test SMP mod_unload aarch64' "$tmp/build-info.txt"
grep -q 'SHA256: [0-9a-f]\{64\}' "$tmp/build-info.txt"
grep -q 'NoMount enabled: false' "$tmp/build-info.txt"
! grep -q 'nomount.ko:' "$tmp/build-info.txt"
echo "ok  write-build-info.sh records vermagic, sha256, and optional NoMount state"

mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args.txt"\ncat > /dev/null\n' "$tmp" > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
run_notify() {
  : > "$tmp/args.txt"
  PATH="$tmp/bin:$PATH" TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 SEND_ZIP="${SEND_ZIP:-false}" SOURCE_BRANCH=calcite \
    KSU_VARIANT=Demo RUN_NUMBER=1 RUN_URL=https://example.invalid/run \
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
KSU_VERSION=33757 LKM_VERMAGIC='5.10.226-calcite-test SMP aarch64' run_notify success
expect success 'Demo app: https://example.invalid/app (33757)'
expect success 'Vermagic: 5.10.226-calcite-test SMP aarch64'
INCLUDE_NOMOUNT=false run_notify success
reject no-nomount 'NoMount:'
expect no-nomount 'Module only (kernelsu.ko)'
KSU_VERSION=abc run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'
printf 'dummyzipdata' > "$tmp/test.zip"
SEND_ZIP=true ZIP_PATH="$tmp/test.zip" MAX_ZIP_BYTES=1 run_notify success
expect oversize 'too large for Telegram'
expect oversize 'example.invalid/run'
LKM_VERMAGIC='5.10.226-calcite-test SMP aarch64' run_notify failure
expect failure 'example.invalid/run'
reject failure 'app: '
reject failure 'Vermagic:'
reject failure 'not a flashable kernel zip'
echo "ok  Telegram notifications verified across success, vermagic, no-nomount, oversize, and failure"
echo "All checks passed."
