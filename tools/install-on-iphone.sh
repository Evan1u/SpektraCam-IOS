#!/usr/bin/env bash
#  install-on-iphone.sh — build Spektra Cam, sign it with YOUR Apple account and install it on YOUR iPhone.
#
#      tools/install-on-iphone.sh                 check, build, sign, install
#      tools/install-on-iphone.sh --check         only check this Mac, the Apple account and the iPhone
#
#  Needs a Mac with Apple silicon, Xcode signed in to an Apple account (a free one works), and the iPhone plugged in.
#  Run it again to update or to renew the 7-day signature: it installs over the app, so photos stay.
#
#  Only if it asks:  TEAM_ID=…    which Apple team signs        DEVICE_ID=…   which iPhone
#                    BUNDLE_ID=…  the app's id; keep the same one for ever, a new id is a second, empty app
set -euo pipefail
cd "$(dirname "$0")/.."
stop() { printf '\nSTOPPED: %s\n' "$1" >&2; exit 1; }
say() { printf '==> %s\n' "$1"; }

# ---- this Mac -------------------------------------------------------------------------------------------------
[ "$(uname -s)" = Darwin ] || stop "this needs a Mac. Without one, use the IPA: see INSTALL.md, Way 1."
[ "$(uname -m)" = arm64 ] || stop "this needs a Mac with Apple silicon (M1 or later)."
version="$(xcodebuild -version 2>/dev/null | awk 'NR==1{print $2}')" || true
[ -n "$version" ] || stop "Xcode is missing or not selected. Install it from the App Store, open it once, then run:
  sudo xcode-select -s /Applications/Xcode.app"
awk -v v="$version" 'BEGIN{split(v,a,"."); exit !(a[1]>27 || (a[1]==27 && a[2]>=1))}' || stop "Xcode $version is too old: Xcode 27.1 or later is needed."
python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null || stop "Python 3.9 or later is needed."
say "Xcode $version"

# ---- the Apple account ----------------------------------------------------------------------------------------
if [ -z "${TEAM_ID:-}" ]; then
  teams="$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c '
import plistlib, sys
prefs = plistlib.loads(sys.stdin.buffer.read())
found = {}
for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams"):
    for teams in (prefs.get(key) or {}).values():
        for t in teams:
            if t.get("teamID"):
                found[t["teamID"]] = t.get("teamName", "") + (" (free)" if t.get("isFreeProvisioningTeam") else "")
for i, name in found.items():
    print(i, name)
')" || teams=""
  [ -n "$teams" ] || stop "Xcode is not signed in. Open Xcode > Settings > Apple Accounts, add your Apple account, then run this again."
  [ "$(printf '%s\n' "$teams" | wc -l)" -eq 1 ] || stop "more than one Apple team. Run again with TEAM_ID=<one of these>:
$teams"
  TEAM_ID="${teams%% *}"
fi
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || stop "TEAM_ID should be 10 letters and digits."
# An id must be unique to one Apple account, and the same every time or the photos do not carry over.
BUNDLE_ID="${BUNDLE_ID:-io.github.evan1u.spektracam.$(printf '%s' "$TEAM_ID" | tr 'A-Z' 'a-z')}"
say "Signing as team $TEAM_ID, app id $BUNDLE_ID"

# ---- the iPhone -----------------------------------------------------------------------------------------------
if [ -z "${DEVICE_ID:-}" ]; then
  list="$(mktemp)"
  xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1 || true
  phones="$(python3 - "$list" <<'PY' || true
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw, link, dev = d.get("hardwareProperties", {}), d.get("connectionProperties", {}), d.get("deviceProperties", {})
    if hw.get("platform") == "iOS" and hw.get("reality", "physical") == "physical" \
            and link.get("pairingState") == "paired" and link.get("tunnelState") != "unavailable":
        print(hw["udid"], dev.get("name", ""), "· Developer Mode", dev.get("developerModeStatus", "unknown"))
PY
)"
  rm -f "$list"
  [ -n "$phones" ] || stop "no iPhone found. Plug it in, unlock it and tap Trust. If it is still missing, open Xcode > Window > Devices and Simulators."
  [ "$(printf '%s\n' "$phones" | wc -l)" -eq 1 ] || stop "more than one device. Run again with DEVICE_ID=<one of these>:
$phones"
  case "$phones" in *"Developer Mode disabled") stop "turn on Settings > Privacy & Security > Developer Mode on the iPhone, let it restart, then run this again." ;; esac
  DEVICE_ID="${phones%% *}"
  say "iPhone: ${phones#* }"
fi
[ "${1:-}" != --check ] || { say "Ready to install."; exit 0; }

# ---- build, sign, install -------------------------------------------------------------------------------------
source tools/project-files.sh
guard_project_files
tools/prepare-engine.sh
SPEKTRAFILM_BUNDLE_ID="$BUNDLE_ID" SPEKTRAFILM_TEAM_ID="$TEAM_ID" SPEKTRAFILM_SIGNING_STYLE=Automatic \
  SPEKTRAFILM_SIGN_IDENTITY="Apple Development" python3 ios/Tools/gen-project.py
say "Building and signing (several minutes the first time). If the Mac asks for a password, it is the Mac's own, for its keychain."
mkdir -p build
xcodebuild -project ios/SpektraLab.xcodeproj -scheme SpektraLab -configuration Release \
  -destination "id=$DEVICE_ID" -derivedDataPath build/install \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build > build/install.log 2>&1 || {
    grep -E "error:|requires|No Account|No profiles|limit" build/install.log | sort -u | head -20 >&2 || true
    stop "the build failed. The whole log is in build/install.log."
  }
app=build/install/Build/Products/Release-iphoneos/SpektraLab.app
say "Installing"
xcrun devicectl device install app --device "$DEVICE_ID" "$app" > build/install-device.log 2>&1 || {
  tail -15 build/install-device.log >&2; stop "the iPhone refused the app. Keep it unlocked and try again."; }
if xcrun devicectl device process launch --device "$DEVICE_ID" "$BUNDLE_ID" >/dev/null 2>&1; then
  say "Done: Spektra Cam is open on the iPhone."
else
  say "Installed. It has not been opened yet. On the iPhone: Settings > General > VPN & Device Management > your Apple account > Trust, then open Spektra Cam."
fi
echo "With a free Apple account it stops opening after 7 days. Run this again to renew it. Never delete the app: that erases its photos."
