#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Matte"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
ICON_SRC="assets/AppIcon-1024.png"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

echo "Packaging app icon..."
python3 - "${ICON_SRC}" "${RESOURCES_DIR}/AppIcon.icns" <<'PY'
import sys
from PIL import Image
img = Image.open(sys.argv[1]).convert("RGBA")
img.save(sys.argv[2], format="ICNS", sizes=[(16,16),(32,32),(64,64),(128,128),(256,256),(512,512),(1024,1024)])
PY

echo "Compiling ${APP_NAME}..."
swiftc \
  -O \
  -framework AppKit \
  -framework Carbon \
  -framework ServiceManagement \
  Sources/Matte.swift \
  -o "${MACOS_DIR}/${APP_NAME}"

cat > "${CONTENTS}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Matte</string>
    <key>CFBundleIdentifier</key>
    <string>local.sarveshrasal.matte</string>
    <key>CFBundleName</key>
    <string>Matte</string>
    <key>CFBundleDisplayName</key>
    <string>Matte</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleVersion</key>
    <string>4</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.2</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --sign - "${APP_BUNDLE}"

echo "Built ${PWD}/${APP_BUNDLE}"
