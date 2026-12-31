#!/bin/bash
# Builds WinMouse.app with plain swiftc. A handful of files needs no Xcode project, and SwiftPM
# cannot run inside a sandboxed shell (it nests its own sandbox for the manifest).
#   ./build.sh            self-test, then build/WinMouse.app (arm64 + x86_64)
#   ./build.sh selftest   self-test only
#   ./build.sh dmg        all of the above, then build/WinMouse-<version>.dmg
# CODESIGN_IDENTITY signs with that certificate instead of ad hoc; NOTARY_KEY (path of the App Store
# Connect .p8) and NOTARY_KEY_ID also notarize and staple the disk image. See docs/releasing.md.
set -euo pipefail
cd "$(dirname "$0")"

# xcrun caches under /var/folders, which sandboxed shells may not write; its warnings are harmless.
# -disable-sandbox: SwiftUI's macros (@State since SDK 27) run in a plugin server that the compiler
# would otherwise wrap in its own sandbox, which fails when the shell is already sandboxed.
SDK="$(xcrun --show-sdk-path 2>/dev/null)"
MIN=14.0
# The module cache goes under build/ for the same reason: the default lives in /var/folders.
SWIFTC=(xcrun swiftc -O -whole-module-optimization -swift-version 6 -disable-sandbox -sdk "$SDK" -module-cache-path build/ModuleCache)
mkdir -p build

# Reference math, event mapping and update file checks; no event tap or HID writes.
TESTED=(Sources/WinMouse/WindowsPointer.swift Sources/WinMouse/WindowsImport.swift Sources/WinMouse/ScrollAnimation.swift
        Sources/WinMouse/WheelEvents.swift Sources/WinMouse/Buttons.swift Sources/WinMouse/Settings.swift Sources/Shared/UpdateSupport.swift)
"${SWIFTC[@]}" -target "$(uname -m)-apple-macos$MIN" "${TESTED[@]}" Sources/SelfTest/*.swift -o build/selftest
build/selftest
[[ "${1:-}" == "selftest" ]] && exit 0

APP="build/WinMouse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# One architecture in the background, the other here; `wait` with its PID fails the build if it failed.
compile() {
    "${SWIFTC[@]}" -parse-as-library -target "$1-apple-macos$MIN" Sources/WinMouse/*.swift Sources/Shared/*.swift -o "build/WinMouse-$1" &&
    "${SWIFTC[@]}" -parse-as-library -target "$1-apple-macos$MIN" Sources/UpdateHelper/main.swift Sources/Shared/*.swift -o "build/WinMouseUpdater-$1"
}
compile x86_64 & intel=$!
compile arm64
wait "$intel"
lipo -create build/WinMouse-arm64 build/WinMouse-x86_64 -output "$APP/Contents/MacOS/WinMouse"
lipo -create build/WinMouseUpdater-arm64 build/WinMouseUpdater-x86_64 -output "$APP/Contents/MacOS/WinMouseUpdater"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj Resources/AppIcon.icns "$APP/Contents/Resources/"
cp LICENSE NOTICE "$APP/Contents/Resources/"

# The Accessibility permission is tied to the signature. An ad-hoc signature changes with every build,
# so macOS forgets the permission after a rebuild; CODESIGN_IDENTITY avoids that. Name the certificate
# by its SHA-1 (`security find-identity -v -p codesigning`): a keychain can hold several teams' ones.
# Notarization needs the hardened runtime and Apple's timestamp.
SIGN=(codesign --force --sign "${CODESIGN_IDENTITY:--}")
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then SIGN+=(--options runtime --timestamp); else SIGN+=(--timestamp=none); fi
"${SIGN[@]}" "$APP/Contents/MacOS/WinMouseUpdater"
"${SIGN[@]}" "$APP"
for binary in WinMouse WinMouseUpdater; do
    executable="$APP/Contents/MacOS/$binary"
    lipo "$executable" -verify_arch arm64
    lipo "$executable" -verify_arch x86_64
done
codesign --verify --deep --strict "$APP"
cmp LICENSE "$APP/Contents/Resources/LICENSE"
cmp NOTICE "$APP/Contents/Resources/NOTICE"
echo "Ready: $APP"
[[ "${1:-}" == "dmg" ]] || exit 0

# A disk image with the app and a link to /Applications, so installing is one drag.
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
DMG="build/WinMouse-$VERSION.dmg"
STAGE="build/dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "WinMouse $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then codesign --force --sign "$CODESIGN_IDENTITY" --timestamp "$DMG"; fi
if [[ -n "${NOTARY_KEY:-}" ]]; then
    # The requirement in UpdateSupport.swift: installed copies refuse an update from any other team.
    codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "4FHPU4QAXA"' "$APP" "$DMG"
    auth=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID")
    # The verdict is in the answer, not the exit status; a refusal still has a log to show.
    answer=$(xcrun notarytool submit "$DMG" "${auth[@]}" --wait --timeout 30m --output-format json) || true
    echo "$answer"
    if [[ "$(plutil -extract status raw - <<< "$answer")" != Accepted ]]; then
        xcrun notarytool log "$(plutil -extract id raw - <<< "$answer")" "${auth[@]}"
        exit 1
    fi
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi
# From the final file: signing and stapling change its checksum.
if [[ "$VERSION" != *-* ]]; then
    python3 scripts/update-manifest.py "$VERSION" "$DMG" > build/update.json
fi
echo "Ready: $DMG"
