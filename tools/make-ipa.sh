#!/usr/bin/env bash
#  make-ipa.sh — build the unsigned IPA for a GitHub release, into build/release/. Carries no Apple account or team:
#  whoever installs it signs it with their own (ad hoc, so that signing tools can read the entitlements it asks for).
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/project-files.sh
guard_project_files
tools/prepare-engine.sh
env -u SPEKTRAFILM_BUNDLE_ID -u SPEKTRAFILM_TEAM_ID -u SPEKTRAFILM_SIGNING_STYLE -u SPEKTRAFILM_SIGN_IDENTITY \
  -u SPEKTRAFILM_CAMERA_CONTROL python3 ios/Tools/gen-project.py
version="$(sed -n 's/^VERSION, BUILD = "\([^"]*\)".*/\1/p' ios/Tools/gen-project.py)"
xcodebuild -project ios/SpektraLab.xcodeproj -scheme SpektraLab -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/ipa CODE_SIGNING_ALLOWED=NO build > build/ipa.log 2>&1 || {
    grep "error:" build/ipa.log | sort -u | head -20 >&2 || true; echo "failed: see build/ipa.log" >&2; exit 1; }
stage="$(mktemp -d)"
mkdir -p "$stage/Payload" build/release
cp -R build/ipa/Build/Products/Release-iphoneos/SpektraLab.app "$stage/Payload/"
if [ -e "$stage/Payload/SpektraLab.app/embedded.mobileprovision" ]; then echo "refusing: the app has a provisioning profile" >&2; exit 1; fi
# The debug symbols name this Mac's folders; they stay behind in the dSYM.
strip -S -x "$stage/Payload/SpektraLab.app/SpektraLab" "$stage/Payload/SpektraLab.app/PlugIns/ShareExtension.appex/ShareExtension"
# Xcode wants a provisioning profile for an app group even ad hoc, so the signing is done here: extension, then app.
codesign --force --sign - --timestamp=none --entitlements ios/ShareExtension/ShareExtension.entitlements \
  "$stage/Payload/SpektraLab.app/PlugIns/ShareExtension.appex"
codesign --force --sign - --timestamp=none --entitlements ios/SpektraLab/SpektraLab.entitlements "$stage/Payload/SpektraLab.app"
ipa="build/release/SpektraCam-$version-unsigned.ipa"
python3 ios/Tools/repack-ipa.py "$stage" "$ipa"
rm -rf "$stage"
stat -f "size %z" "$ipa"
shasum -a 256 "$ipa"
