#!/usr/bin/env bash
# Resolve KernelSU variant metadata from config/variants.json into GITHUB_OUTPUT.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KSU_VARIANT="${KSU_VARIANT:-}"
if [[ -z "$KSU_VARIANT" ]]; then
  echo "Error: KSU_VARIANT must be set" >&2
  exit 1
fi

output_lines="$(python3 - "$CONFIG_FILE" "$KSU_VARIANT" <<'PY'
import json
import sys

cfg_path, variant = sys.argv[1:3]
cfg = json.load(open(cfg_path, encoding="utf-8"))
variants = cfg["variants"]

if variant == "NoMount-only":
    print("include_ksu=false")
    print("artifact_name=nomount-lkm-marble")
elif variant in variants:
    entry = variants[variant]
    print("include_ksu=true")
    print(f"artifact_name=kernelsu-lkm-{variant}")
    print(f"repo={entry['repo']}")
    print(f"branch={entry['branch']}")
    print(f"apk={entry['apk']}")
else:
    sys.exit(f"Unsupported KernelSU variant: {variant}")
PY
)"

while IFS='=' read -r k v; do
  [[ -n "$k" ]] || continue
  append_github_output "$k" "$v"
  echo "${k}=${v}"
done <<< "$output_lines"
