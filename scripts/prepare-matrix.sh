#!/usr/bin/env bash
# Validate workflow_dispatch input combinations and emit the build matrix JSON array.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KSU_VARIANT="${KSU_VARIANT:-}"
KSU_REF="${KSU_REF:-}"
INCLUDE_NOMOUNT="${INCLUDE_NOMOUNT:-true}"

ksu_ref="$(trim "$KSU_REF")"

variants_json="$(python3 - "$CONFIG_FILE" "$KSU_VARIANT" "$ksu_ref" "$INCLUDE_NOMOUNT" <<'PY'
import json
import sys

cfg_path, chosen, ksu_ref, include_nomount = sys.argv[1:5]
cfg = json.load(open(cfg_path, encoding="utf-8"))
known_variants = list(cfg["variants"].keys())

if chosen == "All":
    if ksu_ref:
        sys.exit("Error: ksu_ref cannot be used when ksu_variant is All (each variant has its own repository).")
    result = known_variants
elif chosen == "NoMount-only":
    if include_nomount != "true":
        sys.exit("Error: include_nomount must be enabled when ksu_variant is NoMount-only.")
    if ksu_ref:
        sys.exit("Error: ksu_ref cannot be used when ksu_variant is NoMount-only.")
    result = ["NoMount-only"]
elif chosen in known_variants:
    result = [chosen]
else:
    sys.exit(f"Error: unsupported ksu_variant '{chosen}'")

print(json.dumps(result, separators=(",", ":")))
PY
)"

append_github_output "variants" "$variants_json"
echo "Resolved build matrix: ${variants_json}"
