#!/usr/bin/env bash
# Idempotently create or update a GitHub Release with prepared LKM assets.
set -euo pipefail

SOURCE_BRANCH="${SOURCE_BRANCH:-unknown}"
KSU_VARIANT="${KSU_VARIANT:-unknown}"
RUN_NUMBER="${RUN_NUMBER:-0}"
RELEASE_DIR="${RELEASE_DIR:-release-assets}"
NOTES_FILE="${NOTES_FILE:-release-notes.md}"

if [[ ! -d "$RELEASE_DIR" ]]; then
  echo "Error: RELEASE_DIR not found: ${RELEASE_DIR}" >&2
  exit 1
fi
if [[ ! -s "$NOTES_FILE" ]]; then
  echo "Error: NOTES_FILE missing or empty: ${NOTES_FILE}" >&2
  exit 1
fi

shopt -s nullglob
assets=("$RELEASE_DIR"/*)
shopt -u nullglob
if [[ "${#assets[@]}" -eq 0 ]]; then
  echo "Error: no files found in ${RELEASE_DIR}" >&2
  exit 1
fi

tag="lkm-${SOURCE_BRANCH}-r${RUN_NUMBER}"
title="AOSPA Marble LKM (${SOURCE_BRANCH} · ${KSU_VARIANT} · r${RUN_NUMBER})"

if gh release view "$tag" >/dev/null 2>&1; then
  echo "Release ${tag} already exists; updating assets and notes..."
  gh release upload "$tag" "${assets[@]}" --clobber
  gh release edit "$tag" --title "$title" --notes-file "$NOTES_FILE"
else
  echo "Creating release ${tag}..."
  gh release create "$tag" "${assets[@]}" --title "$title" --notes-file "$NOTES_FILE"
fi
