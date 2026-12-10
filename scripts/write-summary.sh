#!/usr/bin/env bash
# Write a rich Markdown job summary to GITHUB_STEP_SUMMARY and extract an error excerpt on failure.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"
LOG_FILE="${LOG_FILE:-$ROOT/build-output.log}"
DIST_DIR="${DIST_DIR:-$ROOT/lkm-dist}"
KERNEL_TREE="${KERNEL_TREE:-$ROOT/kernel_platform/xiaomi/sm8450}"
JOB_STATUS="${JOB_STATUS:-unknown}"
SOURCE_BRANCH="${SOURCE_BRANCH:-unknown}"
KSU_VARIANT="${KSU_VARIANT:-unknown}"
INCLUDE_KSU="${INCLUDE_KSU:-true}"
INCLUDE_NOMOUNT="${INCLUDE_NOMOUNT:-true}"
RUN_NUMBER="${RUN_NUMBER:-?}"

extract_error_excerpt() {
  local log="$1"
  [[ -s "$log" ]] || return 0
  python3 - "$log" <<'PY'
import re, sys

ansi_re = re.compile(r"\x1b\[[0-9;]*[a-zA-Z]")
err_re = re.compile(r"(fatal error:|error:|Error:|aborting build|No such file|not found|failed|mismatch)", re.IGNORECASE)

lines = []
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as f:
    for raw in f:
        clean = ansi_re.sub("", raw).strip()
        if clean:
            lines.append(clean)

chosen = ""
for line in reversed(lines):
    if err_re.search(line) and not line.startswith("make["):
        chosen = line
        break
if not chosen and lines:
    chosen = lines[-1]

print(chosen[:200])
PY
}

if [[ "$JOB_STATUS" != "success" ]]; then
  excerpt="$(extract_error_excerpt "$LOG_FILE" || true)"
  if [[ -n "$excerpt" ]]; then
    append_github_env "ERROR_EXCERPT" "$excerpt"
  fi
fi

if [[ -z "$SUMMARY_FILE" ]]; then
  exit 0
fi

case "$JOB_STATUS" in
  success) badge="✅ Build Succeeded" ;;
  cancelled) badge="⚠️ Build Cancelled" ;;
  *) badge="❌ Build Failed" ;;
esac

{
  echo "## ${badge}: \`marble\` / \`${SOURCE_BRANCH}\` / \`${KSU_VARIANT}\` (r${RUN_NUMBER})"
  echo
  echo "| Field | Value |"
  echo "| --- | --- |"
  echo "| **AOSPA branch** | \`${SOURCE_BRANCH}\` |"
  if [[ -d "$KERNEL_TREE" ]]; then
    krev="$(revision "$KERNEL_TREE")"
    echo "| **Kernel commit** | \`${krev:0:12}\` |"
  fi
  if [[ -n "${LKM_VERMAGIC:-}" ]]; then
    echo "| **Vermagic** | \`${LKM_VERMAGIC}\` |"
  fi
  if [[ "$INCLUDE_KSU" != "false" ]]; then
    echo "| **KernelSU variant** | \`${KSU_VARIANT}\` |"
    [[ -n "${KSU_VERSION:-}" ]] && echo "| **KernelSU version** | \`${KSU_VERSION}\` |"
    [[ -n "${KSU_REF:-}" ]] && echo "| **KernelSU commit** | \`${KSU_REF:0:12}\` |"
    [[ -n "${KSU_MANAGER_PKG:-}" ]] && echo "| **Manager package** | \`${KSU_MANAGER_PKG}\` |"
    [[ -n "${KSU_MANAGER_HASH:-}" ]] && echo "| **Manager sig hash** | \`${KSU_MANAGER_HASH:0:16}…\` |"
  fi
  if [[ "$INCLUDE_NOMOUNT" != "false" ]]; then
    nm_val="${NOMOUNT_TAG:-untagged}"
    [[ -n "${NOMOUNT_REF:-}" ]] && nm_val="${nm_val} (\`${NOMOUNT_REF:0:12}\`)"
    echo "| **NoMount** | ${nm_val} |"
    [[ -n "${NOMOUNT_ABI_VERSION:-}" ]] && echo "| **NoMount ABI** | \`v${NOMOUNT_ABI_VERSION}\` (required \`v${NOMOUNT_REQUIRED_ABI:-?}\`) |"
    [[ -n "${NOMOUNT_KO_PATH:-}" ]] && echo "| **NoMount module LKM** | \`${NOMOUNT_KO_PATH}\` |"
  fi
  echo "| **ccache** | \`${USE_CCACHE:-false}\` |"
  echo

  if [[ "$JOB_STATUS" == "success" && -d "$DIST_DIR" ]]; then
    echo "### Staged Outputs"
    echo
    echo "| File | Size | SHA256 |"
    echo "| --- | ---: | --- |"
    for f in "$DIST_DIR"/*; do
      [[ -f "$f" ]] || continue
      fname="$(basename "$f")"
      fsize="$(stat -c%s "$f")"
      fsha="$(sha256_of "$f")"
      echo "| \`${fname}\` | ${fsize} B | \`${fsha:0:16}…\` |"
    done
    echo
  fi

  if [[ "$JOB_STATUS" != "success" && -s "$LOG_FILE" ]]; then
    echo "### Build Failure Tail (last 40 lines)"
    echo
    echo '```text'
    tail -n 40 "$LOG_FILE" | sed -E 's/\x1b\[[0-9;]*[a-zA-Z]//g'
    echo '```'
    echo
  fi
} >> "$SUMMARY_FILE"
