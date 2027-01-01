#!/usr/bin/env bash
# Build an UNSIGNED PhoneDive IPA from upstream tamtom/phonedive
# (GPL-3.0, created by Omar Altamimi — https://github.com/tamtom/phonedive)
# for personal sideload signing (e.g. FlareStore with your own certificate).
# Attribution/About screen in the app is kept intact; source is upstream.
# Retry trigger: run 1 on 2026-12-31 never acquired a hosted xcode-27
# runner (GitHub macOS capacity shortage; job cancelled with 0 steps),
# so no build step ran. This comment-only change re-triggers the build.
# Off-peak retry 2027-01-01: runs 1 and 2 on 2026-12-31 both failed
# before starting (no Xcode 27 hosted runner assigned, 0 steps).
# Comment-only change to re-trigger in GitHub's off-peak window.
set -euo pipefail

UPSTREAM_REPO="https://github.com/tamtom/phonedive.git"
UPSTREAM_COMMIT="8d2798acd43024428973f0808d12eea89acf6528"
BUNDLE_ID="com.jeetsuchak.phonedive"
export RUSTUP_TOOLCHAIN="1.95.0"
export PATH="$HOME/.cargo/bin:$PATH"

echo "== Select Xcode 27.2 if available =="
ls -d /Applications/Xcode*.app || true
for v in 27.2 27.1 27.0; do
  if [ -d "/Applications/Xcode_${v}.app" ]; then
    sudo xcode-select -s "/Applications/Xcode_${v}.app/Contents/Developer"
    break
  fi
  if [ -d "/Applications/Xcode-${v}.app" ]; then
    sudo xcode-select -s "/Applications/Xcode-${v}.app/Contents/Developer"
    break
  fi
done
xcodebuild -version
echo "iPhoneOS SDK: $(xcrun --sdk iphoneos --show-sdk-version)"
swift --version

echo "== Install tools (xcodegen, ripgrep, Rust) =="
brew install xcodegen ripgrep
xcodegen --version
if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none
fi
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
rustup target add --toolchain "$RUSTUP_TOOLCHAIN" aarch64-apple-ios aarch64-apple-ios-sim
rustup run "$RUSTUP_TOOLCHAIN" rustc --version

echo "== Clone upstream PhoneDive at pinned commit =="
rm -rf upstream
git clone "$UPSTREAM_REPO" upstream
git -C upstream checkout --detach "$UPSTREAM_COMMIT"
git -C upstream log -1 --oneline

echo "== Configure bundle ID =="
cat > upstream/ios/Config/Local.xcconfig <<EOF
PHONEDIVE_BUNDLE_ID = ${BUNDLE_ID}
PHONEDIVE_TEAM =
EOF
cat upstream/ios/Config/Local.xcconfig

cd upstream/ios

echo "== Bootstrap pinned native dependency =="
python3 Scripts/bootstrap.py

echo "== Build native Rust runtime =="
bash Scripts/build-native.sh

echo "== Prepare WebRTC framework =="
bash Scripts/prepare-webrtc.sh

echo "== Generate Xcode project =="
xcodegen generate --spec project.yml
ls -la PhoneDive.xcodeproj

echo "== Build Release (unsigned) =="
xcodebuild \
  -project PhoneDive.xcodeproj \
  -scheme PhoneDive \
  -destination 'generic/platform=iOS' \
  -configuration Release \
  -derivedDataPath DerivedData \
  -skipMacroValidation \
  -skipPackagePluginValidation \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build

cd ../..

echo "== Verify app bundle and package IPA =="
APP="upstream/ios/DerivedData/Build/Products/Release-iphoneos/PhoneDive.app"
test -d "$APP"
echo "-- App bundle --"
ls -la "$APP"
echo "-- PlugIns --"
ls -la "$APP/PlugIns" || true
echo "-- Frameworks --"
ls -la "$APP/Frameworks" || true
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist"; }
APP_ID="$(plist "$APP" CFBundleIdentifier)"
APP_VER="$(plist "$APP" CFBundleShortVersionString || true)"
APP_BUILD="$(plist "$APP" CFBundleVersion || true)"
echo "App bundle ID: $APP_ID version: $APP_VER build: $APP_BUILD"
test "$APP_ID" = "$BUNDLE_ID"
TUNNEL_ID=""
ACTIVITY_ID=""
for appex in "$APP"/PlugIns/*.appex; do
  [ -d "$appex" ] || continue
  id="$(plist "$appex" CFBundleIdentifier)"
  echo "Extension: $(basename "$appex") -> $id"
  case "$id" in
    *.tunnel) TUNNEL_ID="$id" ;;
    *.activity) ACTIVITY_ID="$id" ;;
  esac
done
test "$TUNNEL_ID" = "${BUNDLE_ID}.tunnel"
test "$ACTIVITY_ID" = "${BUNDLE_ID}.activity"
echo "-- Executable --"
file "$APP/PhoneDive"
echo "-- Code signature (expected: unsigned) --"
codesign -dv "$APP" 2>&1 || true
rm -rf Payload PhoneDive-unsigned.ipa
mkdir Payload
cp -R "$APP" Payload/
zip -ry PhoneDive-unsigned.ipa Payload >/dev/null
shasum -a 256 PhoneDive-unsigned.ipa | tee PhoneDive-unsigned.ipa.sha256
SIZE="$(stat -f%z PhoneDive-unsigned.ipa)"
SHA="$(awk '{print $1}' PhoneDive-unsigned.ipa.sha256)"
echo "IPA size bytes: $SIZE"
echo "IPA SHA-256: $SHA"
echo "-- IPA contents (top) --"
unzip -l PhoneDive-unsigned.ipa | head -60
{
  echo "PhoneDive unsigned IPA"
  echo "Upstream: https://github.com/tamtom/phonedive (GPL-3.0, by Omar Altamimi)"
  echo "Upstream commit: $UPSTREAM_COMMIT"
  echo "Bundle ID: $APP_ID"
  echo "Tunnel extension: $TUNNEL_ID"
  echo "Activity extension: $ACTIVITY_ID"
  echo "Version: $APP_VER ($APP_BUILD)"
  echo "IPA size bytes: $SIZE"
  echo "IPA SHA-256: $SHA"
  echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
  echo "Unsigned: sign with your own certificate (e.g. FlareStore) before installing."
} > build-info.txt
cat build-info.txt
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## PhoneDive unsigned IPA"
    echo ""
    echo '```'
    cat build-info.txt
    echo '```'
  } >> "$GITHUB_STEP_SUMMARY"
fi

echo "== Publish GitHub Release asset =="
if [ -n "${GITHUB_REPOSITORY:-}" ] && [ -n "${GH_TOKEN:-}" ]; then
  TAG="phonedive-v1.0.11-unsigned-r${GITHUB_RUN_NUMBER:-0}"
  NOTES="Unsigned PhoneDive IPA for personal sideload signing (FlareStore + your own certificate).

Upstream: https://github.com/tamtom/phonedive (GPL-3.0, created by Omar Altamimi; in-app About/attribution kept intact)
Upstream commit: ${UPSTREAM_COMMIT}
Bundle ID: ${BUNDLE_ID} (extensions ${BUNDLE_ID}.tunnel / ${BUNDLE_ID}.activity)
Size: ${SIZE} bytes
SHA-256: ${SHA}

Not signed and not tested on-device: signing must preserve the packet-tunnel Network Extension entitlement, then pair in-app (iOS 27+, Developer Mode, allow local VPN) and add your own Gemini API key."
  if gh release view "$TAG" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    gh release upload "$TAG" PhoneDive-unsigned.ipa PhoneDive-unsigned.ipa.sha256 build-info.txt \
      --repo "$GITHUB_REPOSITORY" --clobber
  else
    gh release create "$TAG" PhoneDive-unsigned.ipa PhoneDive-unsigned.ipa.sha256 build-info.txt \
      --repo "$GITHUB_REPOSITORY" \
      --target "${GITHUB_SHA:-phonedive-ipa}" \
      --title "PhoneDive v1.0.11 unsigned IPA (run ${GITHUB_RUN_NUMBER:-0})" \
      --notes "$NOTES"
  fi
  echo "Release: https://github.com/${GITHUB_REPOSITORY}/releases/tag/${TAG}"
  echo "IPA direct: https://github.com/${GITHUB_REPOSITORY}/releases/download/${TAG}/PhoneDive-unsigned.ipa"
else
  echo "Skipping release (no GITHUB_REPOSITORY/GH_TOKEN)."
fi

echo "DONE"

