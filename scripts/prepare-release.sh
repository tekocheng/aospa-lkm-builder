#!/usr/bin/env bash
# Assemble GitHub Release assets and Markdown release notes from downloaded job artifacts.
set -euo pipefail

ARTIFACTS_DIR="${ARTIFACTS_DIR:-artifacts}"
RELEASE_DIR="${RELEASE_DIR:-release-assets}"
NOTES_FILE="${NOTES_FILE:-release-notes.md}"
SOURCE_BRANCH="${SOURCE_BRANCH:-unknown}"
RUN_NUMBER="${RUN_NUMBER:-0}"
RUN_URL="${RUN_URL:-}"

rm -rf "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR"

python3 - "$ARTIFACTS_DIR" "$RELEASE_DIR" "$NOTES_FILE" "$SOURCE_BRANCH" "$RUN_NUMBER" "$RUN_URL" <<'PY'
import glob
import hashlib
import os
import re
import shutil
import sys
import zipfile

artifacts_dir, release_dir, notes_file, branch, run_num, run_url = sys.argv[1:7]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def parse_info(path):
    data = {}
    if not os.path.isfile(path):
        return data
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if ": " in line:
                k, v = line.split(": ", 1)
                if k not in data:
                    data[k] = v
    return data

artifact_dirs = sorted(
    d for d in glob.glob(os.path.join(artifacts_dir, "*")) if os.path.isdir(d)
)
if not artifact_dirs:
    sys.exit(f"No artifact directories found in {artifacts_dir}")

variants_rows = []
common_vermagic = ""
common_kernel_rev = ""
common_nomount_tag = ""
common_nomount_ref = ""
common_nomount_ko_path = ""
nomount_zip_name = ""

for adir in artifact_dirs:
    info = parse_info(os.path.join(adir, "build-info.txt"))
    if not common_vermagic and info.get("Vermagic"):
        common_vermagic = info["Vermagic"]
    if not common_kernel_rev and info.get("Kernel"):
        common_kernel_rev = info["Kernel"]
    if not common_nomount_tag and info.get("NoMount tag"):
        common_nomount_tag = info["NoMount tag"]
    if not common_nomount_ref and info.get("NoMount ref"):
        common_nomount_ref = info["NoMount ref"]
    if not common_nomount_ko_path and info.get("Module LKM"):
        common_nomount_ko_path = info["Module LKM"]

    # Copy flashable NoMount metamodule ZIP once to top-level release assets
    for nm_zip in sorted(glob.glob(os.path.join(adir, "NoMount-marble-*.zip"))):
        base = os.path.basename(nm_zip)
        dst = os.path.join(release_dir, base)
        if not os.path.exists(dst):
            shutil.copy2(nm_zip, dst)
            nomount_zip_name = base

    # Bundle KernelSU LKM per variant (excluding the standalone NoMount module zip which is attached separately)
    if os.path.isfile(os.path.join(adir, "kernelsu.ko")):
        variant = info.get("KernelSU variant") or os.path.basename(adir).removeprefix("kernelsu-lkm-")
        bundle_name = f"kernelsu-lkm-{variant}-{branch}-r{run_num}.zip"
        bundle_path = os.path.join(release_dir, bundle_name)
        with zipfile.ZipFile(bundle_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
            for fname in sorted(os.listdir(adir)):
                if fname.startswith("NoMount-marble-") and fname.endswith(".zip"):
                    continue
                full = os.path.join(adir, fname)
                if os.path.isfile(full):
                    zf.write(full, arcname=fname)
        variants_rows.append((
            variant,
            info.get("KernelSU version", "unknown"),
            info.get("KernelSU ref", "unknown")[:12],
            bundle_name,
        ))
    elif not nomount_zip_name:
        # Fallback if a NoMount-only artifact had raw nomount.ko without a repacked zip
        for ko in sorted(glob.glob(os.path.join(adir, "*.ko"))):
            shutil.copy2(ko, os.path.join(release_dir, os.path.basename(ko)))

assets = sorted(
    f for f in os.listdir(release_dir) if os.path.isfile(os.path.join(release_dir, f))
)
if not assets:
    sys.exit("No release assets were produced")

checksums = []
for name in assets:
    digest = sha256_file(os.path.join(release_dir, name))
    checksums.append(f"{digest}  {name}")

sums_path = os.path.join(release_dir, "SHA256SUMS.txt")
with open(sums_path, "w", encoding="utf-8") as f:
    f.write("\n".join(checksums) + "\n")

lines = [
    f"## AOSPA Marble LKM Build (`{branch}` · r{run_num})",
    "",
    f"- **AOSPA source branch:** `{branch}`",
]
if common_kernel_rev:
    lines.append(f"- **Kernel commit:** `{common_kernel_rev[:12]}`")
if common_vermagic:
    lines.append(f"- **Vermagic:** `{common_vermagic}`")
if common_nomount_ref:
    nm_desc = f"`{common_nomount_tag}` (`{common_nomount_ref[:12]}`)" if common_nomount_tag else f"`{common_nomount_ref[:12]}`"
    lines.append(f"- **NoMount:** {nm_desc}")
if run_url:
    lines.append(f"- **Workflow run:** {run_url}")
lines.append("")

if variants_rows:
    lines.extend([
        "### KernelSU LKM Bundles",
        "",
        "> These ZIPs contain `kernelsu.ko` (plus metadata). **They are NOT flashable kernel ZIPs** — extract `kernelsu.ko` and patch `init_boot.img` using the matching KernelSU manager / `ksud`.",
        "",
        "| Variant | Version | Commit | Asset |",
        "| --- | --- | --- | --- |",
    ])
    for variant, ver, ref, bundle in variants_rows:
        lines.append(f"| `{variant}` | `{ver}` | `{ref}` | `{bundle}` |")
    lines.append("")

if nomount_zip_name:
    ko_label = common_nomount_ko_path or "lkm/nomount-android12-5.10.ko"
    lines.extend([
        "### Flashable NoMount Metamodule",
        "",
        f"- **`{nomount_zip_name}`** — pre-repacked with `{ko_label}` built for this kernel. Flash directly in **KernelSU Manager** or **APatch** (Modules tab) and reboot.",
        "",
    ])

lines.extend([
    "### SHA256 Checksums",
    "",
    "```text",
    *checksums,
    "```",
    "",
])

with open(notes_file, "w", encoding="utf-8") as f:
    f.write("\n".join(lines))

print(f"Prepared {len(assets)} release asset(s) in {release_dir} and wrote {notes_file}")
PY
