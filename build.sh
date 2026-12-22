#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
version=$(cat release/version)
swift test
app=".build/product/KongPass.app"
bin="$app/Contents/MacOS/KongPass"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/KongPass.iconset dist
swift release/Icon.swift
iconutil -c icns .build/KongPass.iconset -o "$app/Contents/Resources/KongPass.icns"
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch"
    cp "$(swift build -c release --arch "$arch" --show-bin-path)/KongPass" ".build/KongPass-$arch"
done
lipo -create .build/KongPass-arm64 .build/KongPass-x86_64 -output "$bin"
lipo -info "$bin"
lipo "$bin" -verify_arch arm64 x86_64
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.kongoffice.KongPass</string>
<key>CFBundleName</key><string>KongPass</string>
<key>CFBundleExecutable</key><string>KongPass</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>KongPass.icns</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    "$bin" &
    pid=$!
    sleep 4
    kill -0 "$pid"
    kill "$pid"
fi
ditto -c -k --keepParent "$app" "dist/KongPass-$version.zip"
unzip -tq "dist/KongPass-$version.zip"
(cd dist && shasum -a 256 "KongPass-$version.zip" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
