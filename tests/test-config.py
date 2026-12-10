#!/usr/bin/env python3
"""Validate config/variants.json, manifest.xml, and GitHub Actions YAML files."""
import json
import sys
import xml.etree.ElementTree as ET

try:
    import yaml
except ImportError:
    sys.exit("PyYAML is missing: install python3-yaml")

cfg = json.load(open("config/variants.json", encoding="utf-8"))
errors = []

branches = cfg.get("branches", [])
default_branch = cfg.get("default_branch", "")
default_variant = cfg.get("default_variant", "")
variants = cfg.get("variants", {})
nomount_cfg = cfg.get("nomount", {})

if not branches:
    errors.append("config/variants.json: branches must be non-empty")
if default_branch not in branches:
    errors.append(f"config/variants.json: default_branch {default_branch!r} not in branches {branches}")
if default_variant not in variants:
    errors.append(f"config/variants.json: default_variant {default_variant!r} not in variants {list(variants)}")
if not nomount_cfg.get("repo"):
    errors.append("config/variants.json: nomount.repo must be set")

for name, meta in variants.items():
    for field in ("repo", "branch", "apk"):
        if not meta.get(field):
            errors.append(f"config/variants.json: variant {name} missing {field}")
    if not str(meta.get("apk", "")).startswith("https://"):
        errors.append(f"config/variants.json: variant {name} apk must start with https://")

manifest_root = ET.parse("manifest.xml").getroot()
manifest_revisions = {p.attrib.get("revision") for p in manifest_root.findall("project")}
if default_branch not in manifest_revisions:
    errors.append(f"manifest.xml: default_branch {default_branch!r} not found in revisions {sorted(manifest_revisions)}")
print("ok  config/variants.json & manifest.xml")

yaml_paths = (
    ".github/workflows/build-lkm.yml",
    ".github/workflows/check-updates.yml",
    ".github/workflows/cleanup.yml",
    ".github/workflows/validate.yml",
    ".github/dependabot.yml",
    ".github/actions/setup-build/action.yml",
)
for path in yaml_paths:
    yaml.safe_load(open(path, encoding="utf-8"))
    print("ok ", path)

wf = yaml.safe_load(open(".github/workflows/build-lkm.yml", encoding="utf-8"))
on_block = wf.get(True) or wf.get("on")
inputs = on_block["workflow_dispatch"]["inputs"]

wf_branches = inputs["source_branch"]["options"]
if wf_branches != branches:
    errors.append(f"build-lkm.yml source_branch options {wf_branches} != config branches {branches}")
if inputs["source_branch"]["default"] != default_branch:
    errors.append(f"build-lkm.yml source_branch default != config default_branch {default_branch!r}")

expected_variant_options = [*variants.keys(), "NoMount-only", "All"]
wf_variants = inputs["ksu_variant"]["options"]
if wf_variants != expected_variant_options:
    errors.append(f"build-lkm.yml ksu_variant options {wf_variants} != expected {expected_variant_options}")
if inputs["ksu_variant"]["default"] != default_variant:
    errors.append(f"build-lkm.yml ksu_variant default != config default_variant {default_variant!r}")

if wf.get("env", {}).get("NOMOUNT_REPO") != nomount_cfg.get("repo"):
    errors.append("build-lkm.yml env.NOMOUNT_REPO does not match config/variants.json nomount.repo")

if len(inputs) > 10:
    errors.append(f"build-lkm.yml has {len(inputs)} workflow_dispatch inputs (GitHub limit is 10)")

cu = yaml.safe_load(open(".github/workflows/check-updates.yml", encoding="utf-8"))
cu_inputs = (cu.get(True) or cu.get("on"))["workflow_dispatch"]["inputs"]
if cu_inputs["source_branch"]["options"] != branches:
    errors.append("check-updates.yml source_branch options do not match config branches")

if errors:
    sys.exit("\n".join(errors))

print("ok ", len(variants), "variants:", ", ".join(variants.keys()))
print("ok ", len(branches), "branches:", ", ".join(branches))
