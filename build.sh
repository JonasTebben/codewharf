#!/bin/bash
# Builds "CodeWharf.app" into ./build. Pass --install to copy it to /Applications.
set -euo pipefail
cd "$(dirname "$0")"

# shortcut: native build system because the default (swift-build) fails with Command Line Tools only;
# drop the flag once SwiftPM removes it or Xcode is installed.
BUILD=(--build-system native -c release)
swift run "${BUILD[@]:0:2}" SelfTest
swift build "${BUILD[@]}" --product CodeWharf

APP="build/CodeWharf.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build "${BUILD[@]}" --show-bin-path)/CodeWharf" "$APP/Contents/MacOS/"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/CodeWharf.app" "/Applications/VS Code Launcher.app" # old name
  cp -R "$APP" /Applications/
  echo "Installed to /Applications"
fi
