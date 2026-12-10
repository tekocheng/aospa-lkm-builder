#!/usr/bin/env bash
# Check upstream AOSPA kernel, KernelSU variants, and NoMount for new commits or releases.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

SOURCE_BRANCH="${SOURCE_BRANCH:-calcite}"
STATE_FILE="${STATE_FILE:-$ROOT/state/upstream-${SOURCE_BRANCH}.json}"
MESSAGE_FILE="${MESSAGE_FILE:-$ROOT/state/update-message.txt}"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"
MOCK_CURRENT_JSON="${MOCK_CURRENT_JSON:-}"

mkdir -p "$(dirname "$STATE_FILE")" "$(dirname "$MESSAGE_FILE")"

result="$(python3 - "$CONFIG_FILE" "$SOURCE_BRANCH" "$STATE_FILE" "$MESSAGE_FILE" "$SUMMARY_FILE" "$MOCK_CURRENT_JSON" <<'PY'
import json
import os
import sys
import urllib.request

cfg_path, branch, state_file, msg_file, summary_file, mock_path = sys.argv[1:7]
cfg = json.load(open(cfg_path, encoding="utf-8"))

if branch not in cfg["branches"]:
    sys.exit(f"Unsupported source branch: {branch}")

token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") or ""

def gh_get(url):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "aospa-lkm-builder"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))

def latest_commit(repo, ref):
    data = gh_get(f"https://api.github.com/repos/{repo}/commits/{ref}")
    return data["sha"]

def latest_nomount(repo):
    rel = gh_get(f"https://api.github.com/repos/{repo}/releases/latest")
    tag = rel["tag_name"]
    sha = latest_commit(repo, tag)
    return {"tag": tag, "sha": sha}

if mock_path:
    current = json.load(open(mock_path, encoding="utf-8"))
else:
    current = {
        "aospa_kernel": latest_commit("aospa-shadedark/android_kernel_xiaomi_sm8450", branch),
        "aospa_modules": latest_commit("aospa-shadedark/android_kernel_xiaomi_sm8450-modules", branch),
        "aospa_devicetrees": latest_commit("aospa-shadedark/android_kernel_xiaomi_sm8450-devicetrees", branch),
        "nomount": latest_nomount(cfg["nomount"]["repo"]),
        "variants": {
            name: latest_commit(meta["repo"], meta["branch"])
            for name, meta in cfg["variants"].items()
        },
    }

prev = None
if os.path.isfile(state_file):
    try:
        prev = json.load(open(state_file, encoding="utf-8"))
    except Exception:
        prev = None

def fmt_val(v):
    if isinstance(v, dict):
        tag = v.get("tag", "")
        sha = v.get("sha", "")[:10]
        return f"{tag} ({sha})" if tag else sha
    return str(v)[:10]

changes = []
rows = []

def compare_item(label, cur_v, prev_v):
    changed = prev is not None and cur_v != prev_v
    status = "🆕 updated" if changed else ("📌 baseline" if prev is None else "— unchanged")
    rows.append((label, fmt_val(prev_v) if prev is not None else "—", fmt_val(cur_v), status))
    if changed:
        changes.append(f"- {label}: {fmt_val(prev_v)} -> {fmt_val(cur_v)}")

compare_item(f"AOSPA kernel ({branch})", current["aospa_kernel"], prev.get("aospa_kernel") if prev else None)
compare_item(f"AOSPA modules ({branch})", current["aospa_modules"], prev.get("aospa_modules") if prev else None)
compare_item(f"AOSPA devicetrees ({branch})", current["aospa_devicetrees"], prev.get("aospa_devicetrees") if prev else None)
compare_item("NoMount release", current["nomount"], prev.get("nomount") if prev else None)

prev_variants = (prev or {}).get("variants", {})
for name, sha in current["variants"].items():
    compare_item(f"KernelSU ({name})", sha, prev_variants.get(name))

with open(state_file, "w", encoding="utf-8") as f:
    json.dump(current, f, indent=2, sort_keys=True)
    f.write("\n")

has_updates = "true" if changes else "false"
is_initial = "true" if prev is None else "false"

if changes:
    msg_lines = [f"🔔 Upstream updates detected (marble / {branch}):", *changes]
elif prev is None:
    msg_lines = [
        f"📌 Upstream baseline recorded (marble / {branch}):",
        f"- AOSPA kernel: {fmt_val(current['aospa_kernel'])}",
        f"- NoMount: {fmt_val(current['nomount'])}",
    ]
else:
    msg_lines = [f"✅ No upstream updates (marble / {branch})."]

with open(msg_file, "w", encoding="utf-8") as f:
    f.write("\n".join(msg_lines) + "\n")

if summary_file:
    with open(summary_file, "a", encoding="utf-8") as f:
        f.write(f"## Upstream Status (`marble` / `{branch}`)\n\n")
        f.write("| Component | Previous | Current | Status |\n")
        f.write("| --- | --- | --- | --- |\n")
        for label, old_s, new_s, st in rows:
            f.write(f"| {label} | `{old_s}` | `{new_s}` | {st} |\n")
        f.write("\n")

print(f"has_updates={has_updates}")
print(f"is_initial={is_initial}")
print(f"change_count={len(changes)}")
PY
)"

while IFS='=' read -r k v; do
  [[ -n "$k" ]] || continue
  append_github_output "$k" "$v"
  echo "${k}=${v}"
done <<< "$result"

cat "$MESSAGE_FILE"
