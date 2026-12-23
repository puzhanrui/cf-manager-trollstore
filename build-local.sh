#!/usr/bin/env bash
# 本地 Mac 一键构建（无 Mac 可忽略此文件，走 GitHub Actions）
set -euo pipefail

if ! command -v xcodegen >/dev/null 2>&1; then
  brew install xcodegen
fi

xcodegen generate --spec project.yml

xcodebuild \
  -project CloudflareManager.xcodeproj \
  -scheme CloudflareManager \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$PWD/build/CloudflareManager.xcarchive" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  ENTITLEMENTS_REQUIRED=NO \
  clean archive

APP="build/CloudflareManager.xcarchive/Products/Applications/CloudflareManager.app"
test -d "$APP" || { echo "ERROR: app bundle not found"; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' CloudflareManager/Info.plist)"
IPA_NAME="CF-Manager-v${VERSION}.ipa"
mkdir -p build/Payload
cp -R "$APP" build/Payload/
cd build
zip -qry "$IPA_NAME" Payload
ls -lh "$IPA_NAME"
echo "IPA ready: $PWD/build/$IPA_NAME"
