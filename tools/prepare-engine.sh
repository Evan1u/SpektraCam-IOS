#!/usr/bin/env bash
#  prepare-engine.sh — fetch upstream SpektraLab's film engine, patch it for iOS, fetch LibRaw and pack the
#  resources. Does only what is still missing. Used by install-on-iphone.sh and make-ipa.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

ENGINE_REPO=https://github.com/JamesQiu2005/SpektraLab.git
ENGINE_COMMIT=364c50520f19b800b1fb63c32e0355e41223d058      # SpektraLab 2.5.0
mark=engine/.prepared-for-ios
want="$ENGINE_COMMIT $(cat tools/apply-ios-patch.py tools/engine-ios-gpu.patch | shasum | cut -d' ' -f1)"

if [ ! -d engine ]; then
  echo "==> Film engine (SpektraLab 2.5.0)"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  git init -q "$tmp/src"                      # only the engine/ folder: about 45 MB of upstream's 320
  git -C "$tmp/src" remote add origin "$ENGINE_REPO"
  git -C "$tmp/src" sparse-checkout set --no-cone /engine/
  git -C "$tmp/src" fetch -q --depth 1 --filter=blob:none origin "$ENGINE_COMMIT"
  git -C "$tmp/src" -c advice.detachedHead=false checkout -q FETCH_HEAD
  mkdir "$tmp/out"
  mv "$tmp/src/engine" "$tmp/out/engine"
  python3 tools/apply-ios-patch.py "$tmp/out/engine"
  echo "$want" > "$tmp/out/$mark"
  mv "$tmp/out/engine" engine                 # only a complete, patched engine gets here
elif [ ! -f "$mark" ]; then
  echo "==> Using the engine/ folder that is already here"
elif [ "$(cat "$mark")" != "$want" ]; then
  echo "The film engine changed since engine/ was fetched. Move the engine/ folder away and run this again." >&2
  exit 1
fi

[ -f build/deps/LibRaw-0.22.2/libraw/libraw.h ] || { echo "==> LibRaw 0.22.2"; bash engine/setup-libraw.sh; }

xcrun -sdk iphoneos metal --version >/dev/null 2>&1 || {
  echo "==> Apple's Metal toolchain (one download)"
  xcodebuild -downloadComponent MetalToolchain
}
ios/Tools/build-engine.sh bundle device
