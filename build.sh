#!/bin/zsh
# EKRadio.app을 만듭니다. Xcode 명령어 도구가 필요합니다.
set -e
cd "${0:A:h}"
APP="EKRadio.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R radio_kr.py channels.json logos AppIcon.icns "$APP/Contents/Resources/"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14" App.swift -o "$APP/Contents/MacOS/EKRadio"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>EKRadio</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>local.ekradio</string>
<key>CFBundleName</key><string>EKRadio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsForMedia</key><true/></dict>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "완성: $PWD/$APP"
