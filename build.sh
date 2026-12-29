#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
version=$(cat release/version)
node BrowserTests/test.cjs
swift test
app=".build/product/KongPass.app"
bin="$app/Contents/MacOS/KongPass"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/KongPass.iconset dist
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        pixels=$((size * scale))
        sips -z "$pixels" "$pixels" release/KongPass.png \
            --out ".build/KongPass.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
        generated=".build/KongPass.iconset/icon_${size}x${size}${suffix}.png"
        [[ "$(sips -g pixelWidth "$generated" | awk '/pixelWidth/ { print $2 }')" == "$pixels" ]]
        [[ "$(sips -g pixelHeight "$generated" | awk '/pixelHeight/ { print $2 }')" == "$pixels" ]]
    done
done
iconutil -c icns .build/KongPass.iconset -o "$app/Contents/Resources/KongPass.icns"
helper="$app/Contents/Helpers/KongPassBridge"
mkdir -p "$app/Contents/Helpers" "$app/Contents/Resources/Browser"
cp Browser/{manifest.json,form.js,site.js,inline.js,worker.js,popup.html,popup.js,popup.css} "$app/Contents/Resources/Browser/"
cp .build/KongPass.iconset/icon_128x128.png "$app/Contents/Resources/Browser/icon.png"
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch"
    cp "$(swift build -c release --arch "$arch" --show-bin-path)/KongPassBridge" ".build/Bridge-$arch"
    cp "$(swift build -c release --arch "$arch" --show-bin-path)/KongPass" ".build/KongPass-$arch"
done
lipo -create .build/KongPass-arm64 .build/KongPass-x86_64 -output "$bin"
lipo -create .build/Bridge-arm64 .build/Bridge-x86_64 -output "$helper"
lipo "$helper" -verify_arch arm64 x86_64
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$helper"
if "$helper" chrome-extension://invalid/ </dev/null; then exit 1; fi
lipo -info "$bin"
lipo "$bin" -verify_arch arm64 x86_64
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.kongoffice.KongPass</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.kongoffice.KongPass.browser</string><key>CFBundleURLSchemes</key><array><string>kongpass</string></array></dict></array>
<key>CFBundleName</key><string>KongPass</string>
<key>CFBundleExecutable</key><string>KongPass</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>KongPass.icns</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>34</string>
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

if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    work=$(mktemp -d)
    cp Sources/KongPass/Installer.swift "$work/main.swift"
    sed -i '' 's/import VaultCore/enum Failure: Error { case invalid }/' "$work/main.swift"
    cat >> "$work/main.swift" <<'SWIFT'
let dest = URL(fileURLWithPath:CommandLine.arguments[1])
let zip = URL(fileURLWithPath:CommandLine.arguments[2])
let marker = dest.appendingPathComponent("old")
try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
try Data("old".utf8).write(to:marker)
do {
    _ = try Installer.install(zip,at:dest,version:"0.0.0")
    fatalError("Wrong version accepted")
} catch Failure.invalid {}
precondition(FileManager.default.fileExists(atPath:marker.path))
let backup = try Installer.install(zip,at:dest,version:CommandLine.arguments[3])
precondition(FileManager.default.fileExists(atPath:backup.appendingPathComponent("old").path))
try Installer.run("/usr/bin/codesign",["--verify","--strict",dest.path])
_ = try FileManager.default.replaceItemAt(dest,withItemAt:backup)
precondition(FileManager.default.fileExists(atPath:marker.path))
print("Update install and rollback OK")
SWIFT
    swift "$work/main.swift" "$work/KongPass.app" "$PWD/dist/KongPass-$version.zip" "$version"
fi
