#!/bin/bash
# Regenerates Framely.xcodeproj from project.yml, then downgrades the
# project file format that this XcodeGen/XcodeProj release writes by
# default (77 — recent Xcode 16/"26" only) to 56, a format any Xcode from
# roughly the last several years can open. Without this, an older Xcode
# refuses to read the project at all ("future Xcode project file format").
# The project doesn't use any format-77-only features (verified: no
# PBXFileSystemSynchronizedRootGroup), so this is a safe downgrade.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate

PBXPROJ="Framely.xcodeproj/project.pbxproj"
sed -i '' 's/^\([[:space:]]*objectVersion = \)77;/\156;/' "$PBXPROJ"
sed -i '' 's/\(preferredProjectObjectVersion = \)77;/\156;/' "$PBXPROJ"

echo "Generated Framely.xcodeproj (project file format downgraded to 56 for compatibility)"
