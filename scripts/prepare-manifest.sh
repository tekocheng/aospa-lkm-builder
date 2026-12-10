#!/usr/bin/env bash
# Validate SOURCE_BRANCH against config/variants.json and write a branch-rewritten manifest.xml.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

SOURCE_BRANCH="${SOURCE_BRANCH:-}"
IN_MANIFEST="${IN_MANIFEST:-$ROOT/manifest.xml}"
OUT_MANIFEST="${OUT_MANIFEST:-}"

if [[ -z "$SOURCE_BRANCH" ]]; then
  echo "Error: SOURCE_BRANCH must be set" >&2
  exit 1
fi
if [[ -z "$OUT_MANIFEST" ]]; then
  echo "Error: OUT_MANIFEST must be set" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT_MANIFEST")"

python3 - "$CONFIG_FILE" "$IN_MANIFEST" "$OUT_MANIFEST" "$SOURCE_BRANCH" <<'PY'
import json
import sys
import xml.etree.ElementTree as ET

cfg_path, in_path, out_path, target_branch = sys.argv[1:5]
cfg = json.load(open(cfg_path, encoding="utf-8"))
branches = set(cfg["branches"])
if target_branch not in branches:
    sys.exit(f"Unsupported source branch: {target_branch} (allowed: {', '.join(cfg['branches'])})")

tree = ET.parse(in_path)
root = tree.getroot()
updated = 0
for project in root.findall("project"):
    if project.attrib.get("revision") in branches:
        project.attrib["revision"] = target_branch
        updated += 1

if updated == 0:
    sys.exit(f"No projects in {in_path} matched known branches {sorted(branches)}")

tree.write(out_path, encoding="utf-8", xml_declaration=True)
print(f"Prepared manifest for branch '{target_branch}' ({updated} projects) -> {out_path}")
PY
