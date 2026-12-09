#!/usr/bin/env bash
# Repack an official maxsteeel/nomount release ZIP with a custom-built nomount.ko
# for Xiaomi marble, removing generic GKI LKMs and disabling upstream auto-updates.
set -euo pipefail

NOMOUNT_KO="${NOMOUNT_KO:-}"
OUT_ZIP="${OUT_ZIP:-}"
SOURCE_BRANCH="${SOURCE_BRANCH:-calcite}"
NOMOUNT_REPO="${NOMOUNT_REPO:-maxsteeel/nomount}"
NOMOUNT_TAG="${NOMOUNT_TAG:-}"
LKM_VERMAGIC="${LKM_VERMAGIC:-}"
UPSTREAM_ZIP="${UPSTREAM_ZIP:-}"

if [[ -z "$NOMOUNT_KO" || ! -s "$NOMOUNT_KO" ]]; then
  echo "Error: NOMOUNT_KO must point to a non-empty nomount.ko file" >&2
  exit 1
fi
if [[ -z "$OUT_ZIP" ]]; then
  echo "Error: OUT_ZIP must be set" >&2
  exit 1
fi

if [[ -n "${NOMOUNT_KO_NAME:-}" ]]; then
  ko_name="$NOMOUNT_KO_NAME"
else
  kver="$(printf '%s' "$LKM_VERMAGIC" | grep -oE '^[0-9]+\.[0-9]+' || true)"
  akver="$(printf '%s' "$LKM_VERMAGIC" | grep -oE 'android[0-9]+' | head -n1 || true)"
  kver="${kver:-5.10}"
  akver="${akver:-android12}"
  ko_name="nomount-${akver}-${kver}.ko"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fetch_release_zip() {
  local api_url="$1" json_file="$work/release.json"
  local -a auth_args=()
  local token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  if [[ -n "$token" ]]; then
    auth_args=(-H "Authorization: Bearer ${token}")
  fi

  curl -fsSL --retry 5 --retry-all-errors \
    -H "Accept: application/vnd.github+json" \
    "${auth_args[@]}" \
    "$api_url" -o "$json_file"

  python3 - "$json_file" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
tag = data.get("tag_name", "")
assets = [a for a in data.get("assets", []) if a.get("name", "").endswith(".zip")]
if not assets:
    sys.exit("No .zip asset found in NoMount release")
print(tag)
print(assets[0]["browser_download_url"])
PY
}

upstream_zip="$work/upstream.zip"
if [[ -n "$UPSTREAM_ZIP" ]]; then
  cp "$UPSTREAM_ZIP" "$upstream_zip"
  release_tag="${NOMOUNT_TAG:-local}"
else
  info=""
  if [[ -n "$NOMOUNT_TAG" ]]; then
    if ! info="$(fetch_release_zip "https://api.github.com/repos/${NOMOUNT_REPO}/releases/tags/${NOMOUNT_TAG}" 2>/dev/null)"; then
      echo "::warning::No release asset found for ${NOMOUNT_REPO} tag '${NOMOUNT_TAG}'; falling back to latest release" >&2
      info=""
    fi
  fi
  if [[ -z "$info" ]]; then
    if [[ -z "$NOMOUNT_TAG" ]]; then
      echo "::warning::NoMount checkout is not on a release tag; repacking with latest ${NOMOUNT_REPO} release ZIP" >&2
    fi
    info="$(fetch_release_zip "https://api.github.com/repos/${NOMOUNT_REPO}/releases/latest")"
  fi
  release_tag="$(printf '%s\n' "$info" | sed -n '1p')"
  download_url="$(printf '%s\n' "$info" | sed -n '2p')"
  echo "Downloading upstream NoMount release (${release_tag}): ${download_url}"
  curl -fsSL --retry 5 --retry-all-errors "$download_url" -o "$upstream_zip"
fi

mkdir -p "$work/mod"
python3 - "$upstream_zip" "$work/mod" <<'PY'
import os, sys, zipfile

src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(src, "r") as zf:
    for info in zf.infolist():
        target = os.path.realpath(os.path.join(dst, info.filename))
        if not target.startswith(os.path.realpath(dst) + os.sep) and target != os.path.realpath(dst):
            sys.exit(f"Unsafe path in ZIP: {info.filename}")
        zf.extract(info, dst)
        perm = info.external_attr >> 16
        if perm and not info.is_dir():
            os.chmod(target, perm & 0o777)
PY

if [[ ! -f "$work/mod/module.prop" || ! -f "$work/mod/customize.sh" ]]; then
  echo "Error: upstream NoMount ZIP is missing module.prop or customize.sh" >&2
  exit 1
fi

# Replace generic GKI LKMs with our marble-built nomount.ko
mkdir -p "$work/mod/lkm"
rm -f "$work"/mod/lkm/nomount*.ko
cp "$NOMOUNT_KO" "$work/mod/lkm/${ko_name}"

# Remove updateJson so KernelSU Manager does not overwrite the marble LKM with generic GKI LKMs
python3 - "$work/mod/module.prop" "$SOURCE_BRANCH" <<'PY'
import sys

prop_path, branch = sys.argv[1], sys.argv[2]
suffix = f" [marble-{branch}]"
out_lines = []
with open(prop_path, "r", encoding="utf-8") as f:
    for line in f:
        stripped = line.rstrip("\r\n")
        if stripped.startswith("updateJson="):
            continue
        if stripped.startswith("version=") and suffix not in stripped:
            stripped = f"{stripped}{suffix}"
        out_lines.append(stripped + "\n")
with open(prop_path, "w", encoding="utf-8") as f:
    f.writelines(out_lines)
PY

mkdir -p "$(dirname "$OUT_ZIP")"
out_abs="$(python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$OUT_ZIP")"
rm -f "$out_abs"

python3 - "$work/mod" "$out_abs" "$ko_name" <<'PY'
import os, sys, zipfile

src_dir, out_zip, ko_name = sys.argv[1], sys.argv[2], sys.argv[3]
with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for root, dirs, files in os.walk(src_dir):
        dirs.sort()
        files.sort()
        for fname in files:
            full = os.path.join(root, fname)
            rel = os.path.relpath(full, src_dir).replace(os.sep, "/")
            st = os.stat(full)
            zi = zipfile.ZipInfo(rel)
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (st.st_mode & 0o777) << 16
            with open(full, "rb") as f:
                zf.writestr(zi, f.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)

with zipfile.ZipFile(out_zip, "r") as zf:
    names = set(zf.namelist())
    expected_ko = f"lkm/{ko_name}"
    for req in ("module.prop", "customize.sh", expected_ko):
        if req not in names:
            sys.exit(f"Repacked ZIP missing required entry: {req}")
    other_kos = [n for n in names if n.startswith("lkm/nomount") and n.endswith(".ko") and n != expected_ko]
    if other_kos:
        sys.exit(f"Repacked ZIP still contains unexpected LKMs: {other_kos}")
PY

echo "Repacked NoMount module (${release_tag}) -> ${OUT_ZIP} (lkm/${ko_name}, $(stat -c%s "$out_abs") bytes)"
