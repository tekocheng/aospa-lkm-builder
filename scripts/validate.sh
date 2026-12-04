#!/usr/bin/env bash
# Cheap checks that run in seconds, so a typo does not cost a multi-hour build.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "== Shell syntax"
for f in scripts/*.sh android_kernel_xiaomi_sm8450/build.sh; do
  bash -n "$f"
  echo "ok  $f"
done

echo "== Workflow files and the KernelSU variant table"
python3 - <<'PY'
import re
import sys

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is missing: install python3-yaml")

for path in (".github/workflows/build-lkm.yml", ".github/workflows/cleanup.yml", ".github/actions/setup-build/action.yml"):
    yaml.safe_load(open(path))
    print("ok ", path)

wf = yaml.safe_load(open(".github/workflows/build-lkm.yml"))
options = wf[True]["workflow_dispatch"]["inputs"]["ksu_variant"]["options"]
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
if errors:
    sys.exit("\n".join(errors))
print("ok ", len(cases), "variants:", ", ".join(options))
PY

echo "== Telegram message"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >> "%s/args.txt"\ncat > /dev/null\n' "$tmp" > "$tmp/bin/curl"
chmod +x "$tmp/bin/curl"
run_notify() {
  : > "$tmp/args.txt"
  PATH="$tmp/bin:$PATH" TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 SEND_ZIP=false SOURCE_BRANCH=calcite \
    KSU_VARIANT=Demo RUN_NUMBER=1 RUN_URL=https://example.invalid/run \
    KSU_REF=0123456789abcdef0123456789abcdef01234567 NOMOUNT_REF=fedcba9876543210fedcba9876543210fedcba98 \
    APK_URL=https://example.invalid/app JOB_STATUS="$1" bash scripts/notify-telegram.sh > /dev/null
}
expect() { grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) is missing: $2" >&2; exit 1; }; }
reject() { ! grep -q -- "$2" "$tmp/args.txt" || { echo "Telegram message ($1) must not contain: $2" >&2; exit 1; }; }
run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'
reject success 'example.invalid/run'
expect success 'not a flashable kernel zip'
KSU_VERSION=33757 run_notify success
expect success 'Demo app: https://example.invalid/app (33757)'
KSU_VERSION=abc run_notify success
expect success 'Demo app: https://example.invalid/app (g01234567)'
run_notify failure
expect failure 'example.invalid/run'
reject failure 'app: '
reject failure 'not a flashable kernel zip'
echo "ok  success shows the app link, version and zip note; failure shows the run link"
echo "All checks passed."
