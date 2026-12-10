#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for branch in calcite beryl vauxite; do
  out="$tmp/manifest-${branch}.xml"
  SOURCE_BRANCH="$branch" OUT_MANIFEST="$out" bash scripts/prepare-manifest.sh > /dev/null
  python3 - "$out" "$branch" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
branch = sys.argv[2]
matched = [p.attrib["name"] for p in root.findall("project") if p.attrib.get("revision") == branch]
assert len(matched) == 4, (branch, matched)
PY
done

if SOURCE_BRANCH=nonexistent OUT_MANIFEST="$tmp/bad.xml" bash scripts/prepare-manifest.sh 2>/dev/null; then
  echo "prepare-manifest.sh must reject unsupported branch" >&2
  exit 1
fi

echo "ok  prepare-manifest.sh rewrites XML cleanly for all supported branches and rejects unknown ones"
