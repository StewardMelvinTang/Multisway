#!/usr/bin/env python3
"""Add Multisway/Assets.xcassets to the Multisway target and select AppIcon — for the hand-written
Multisway.xcodeproj (objectVersion 56, explicit groups, no Resources build phase yet).

Usage (from the checkout root, after copying the catalog to Multisway/Assets.xcassets):
    python3 add_asset_catalog.py Multisway.xcodeproj/project.pbxproj

What it does (idempotent; refuses to run if the IDs it needs are taken):
  1. PBXFileReference for Assets.xcassets (folder.assetcatalog) inside the "Multisway" group
  2. PBXBuildFile "Assets.xcassets in Resources"
  3. A PBXResourcesBuildPhase, appended to the Multisway target's buildPhases
  4. ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon in the target's Debug and Release configurations
Doing the same in Xcode: drag the catalog into the Multisway group with target membership "Multisway",
then Target ▸ General ▸ App Icons ▸ App Icon = AppIcon.
"""
import re
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
if "Assets.xcassets" in src:
    print("Assets.xcassets is already referenced; nothing to do.")
    sys.exit(0)

FILE, BUILD, PHASE = "A10000000000000000000060", "A10000000000000000000061", "A10000000000000000000062"
for oid in (FILE, BUILD, PHASE):
    if oid in src:
        sys.exit(f"Object ID {oid} already exists; pick free IDs and edit this script.")

TARGET, GROUP = "A10000000000000000000001", "A10000000000000000000007"
TARGET_CONFIGS = ("A10000000000000000000042", "A10000000000000000000043")

objects = (
    f'\t\t{FILE} /* Assets.xcassets */ = {{ isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; '
    f'path = Assets.xcassets; sourceTree = "<group>"; }};\n'
    f'\t\t{BUILD} /* Assets.xcassets in Resources */ = {{ isa = PBXBuildFile; fileRef = {FILE} /* Assets.xcassets */; }};\n'
    f'\t\t{PHASE} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n'
    f'\t\t\tfiles = (\n\t\t\t\t{BUILD} /* Assets.xcassets in Resources */,\n\t\t\t);\n'
    f'\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n'
)
src, n = re.subn(r"(\tobjects = \{\n)", lambda m: m.group(1) + objects, src, count=1)
assert n == 1, "objects section not found"

# target build phases
pat = re.compile(rf"({TARGET} /\* Multisway \*/ = \{{.*?buildPhases = \()(.*?)(\);)", re.S)
src, n = pat.subn(lambda m: m.group(1) + m.group(2) + f"{PHASE} /* Resources */," + m.group(3), src, count=1)
assert n == 1, "target buildPhases not found"

# Multisway group children
pat = re.compile(rf"({GROUP} /\* Multisway \*/ = \{{\s*isa = PBXGroup;\s*children = \()(.*?)(\);)", re.S)
src, n = pat.subn(lambda m: m.group(1) + m.group(2) + f"\t{FILE} /* Assets.xcassets */,\n\t\t\t" + m.group(3), src, count=1)
assert n == 1, "Multisway group not found"

# app icon build setting
for cfg in TARGET_CONFIGS:
    pat = re.compile(rf"({cfg} /\* \w+ \*/ = \{{\s*isa = XCBuildConfiguration;\s*buildSettings = \{{\n)")
    src, n = pat.subn(lambda m: m.group(1) + "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n", src, count=1)
    assert n == 1, f"configuration {cfg} not found"

open(path, "w", encoding="utf-8").write(src)
print("Added Assets.xcassets (Resources phase) and set ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon.")
