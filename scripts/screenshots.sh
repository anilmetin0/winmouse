#!/bin/bash
# Draws the app's windows in English and Turkish into docs/assets/ (needs cwebp).
# The real app does not run: no event tap, no mouse settings, its own empty preferences.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=build/Screenshots.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/screenshots
cp -R Resources/*.lproj "$APP/Contents/Resources/"
sed 's/io.github.anilmetin0.winmouse/&.screenshots/' Resources/Info.plist > "$APP/Contents/Info.plist"
sed 's/^@main$//' Sources/WinMouse/App.swift > build/screenshots/App.swift
SOURCES=()
for file in Sources/WinMouse/*.swift; do [[ "$file" == */App.swift ]] || SOURCES+=("$file"); done
xcrun swiftc -swift-version 6 -disable-sandbox -parse-as-library -module-cache-path build/ModuleCache -target "$(uname -m)-apple-macos14.0" \
    build/screenshots/App.swift scripts/screenshots.swift "${SOURCES[@]}" Sources/Shared/*.swift -o "$APP/Contents/MacOS/WinMouse"
codesign --force --sign - "$APP" 2>/dev/null
for language in en tr; do
    region=$([[ $language == en ]] && echo en_US || echo tr_TR)
    mkdir -p "build/screenshots/$language"
    "$APP/Contents/MacOS/WinMouse" "build/screenshots/$language" Resources/AppIcon.icns -AppleLanguages "($language)" -AppleLocale "$region"
    for png in "build/screenshots/$language"/*.png; do
        cwebp -quiet -q 90 "$png" -o "docs/assets/$language-$(basename "$png" .png).webp"
    done
done
