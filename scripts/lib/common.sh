#!/usr/bin/env bash
# Shared helper functions for aospa-lkm-builder scripts.

ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
CONFIG_FILE="${CONFIG_FILE:-$ROOT/config/variants.json}"

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

revision() {
  local path="$1"
  if git -C "$path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$path" rev-parse HEAD
  else
    printf '%s' "unavailable"
  fi
}

vermagic_of() {
  local ko="$1" val="" modinfo_bin=""
  if command -v modinfo >/dev/null 2>&1; then
    modinfo_bin="$(command -v modinfo)"
  elif [ -x /sbin/modinfo ]; then
    modinfo_bin="/sbin/modinfo"
  fi
  if [ -n "$modinfo_bin" ]; then
    val="$("$modinfo_bin" -F vermagic "$ko" 2>/dev/null | head -n1 || true)"
  fi
  if [ -z "$val" ] && command -v strings >/dev/null 2>&1; then
    val="$(strings "$ko" | grep -m1 '^vermagic=' | cut -d= -f2- || true)"
  fi
  printf '%s' "$val"
}

sha256_of() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  else
    printf '%s' "unavailable"
  fi
}

verify_git_ref() {
  local dir="$1" ref="$2" label="${3:-ref}"
  local actual expected
  actual="$(git -C "$dir" rev-parse HEAD)"
  expected="$(git -C "$dir" rev-parse "${ref}^{commit}" 2>/dev/null || git -C "$dir" rev-parse "origin/${ref}^{commit}")"
  if [[ "$actual" != "$expected" ]]; then
    echo "Requested ${label} '${ref}' resolved to ${expected}, but checked out ${actual}" >&2
    return 1
  fi
}

nomount_ko_name_from_vermagic() {
  local vermagic="${1:-}"
  local defaults default_kver default_akver kver akver
  defaults="$(python3 - "$CONFIG_FILE" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1]))
nm = cfg.get("nomount", {})
print(nm.get("default_kver", "5.10"))
print(nm.get("default_akver", "android12"))
PY
)"
  default_kver="$(printf '%s\n' "$defaults" | sed -n '1p')"
  default_akver="$(printf '%s\n' "$defaults" | sed -n '2p')"
  kver="$(printf '%s' "$vermagic" | grep -oE '^[0-9]+\.[0-9]+' || true)"
  akver="$(printf '%s' "$vermagic" | grep -oE 'android[0-9]+' | head -n1 || true)"
  printf 'nomount-%s-%s.ko' "${akver:-$default_akver}" "${kver:-$default_kver}"
}

append_github_env() {
  local key="$1" value="$2"
  if [[ -n "${GITHUB_ENV:-}" ]]; then
    printf '%s=%s\n' "$key" "$value" >> "$GITHUB_ENV"
  fi
}

append_github_output() {
  local key="$1" value="$2"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s=%s\n' "$key" "$value" >> "$GITHUB_OUTPUT"
  fi
}
