#!/bin/sh
# Calls swiftc directly, so it works with just the Command Line Tools.
#   ./build.sh        build HerdrIsland.app
#   ./build.sh test   run the tests
set -eu
cd "$(dirname "$0")"

out=.build
mkdir -p "$out"
flags="-swift-version 6 -target $(uname -m)-apple-macosx14.0 -I $out -L $out"

swiftc $flags -O -enable-testing -parse-as-library -emit-module -emit-library -static \
    -module-name HerdrIslandCore -emit-module-path "$out/HerdrIslandCore.swiftmodule" \
    -o "$out/libHerdrIslandCore.a" Sources/HerdrIslandCore/*.swift

if [ "${1:-}" = test ]; then
    dev=$(xcode-select -p)
    frameworks=$dev/Library/Developer/Frameworks
    swiftc $flags -parse-as-library -lHerdrIslandCore \
        -F "$frameworks" -plugin-path "$dev/usr/lib/swift/host/plugins/testing" \
        -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$dev/Library/Developer/usr/lib" \
        -o "$out/tests" Tests/HerdrIslandCoreTests/*.swift
    exec "$out/tests"
fi

swiftc $flags -O -lHerdrIslandCore -o "$out/HerdrIsland" Sources/HerdrIsland/*.swift

app=HerdrIsland.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$out/HerdrIsland" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>HerdrIsland</string>
    <key>CFBundleIdentifier</key><string>dev.local.herdr-island</string>
    <key>CFBundleName</key><string>Herdr Island</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $PWD/$app"
