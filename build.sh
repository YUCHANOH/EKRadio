#!/bin/zsh
# build/EKRadio.app과 설치 프로그램 build/EKRadio-<버전>.pkg를 만듭니다. Xcode 명령어 도구가 필요합니다.
set -e
cd "${0:A:h}"
VERSION=1.2
[ -x build/ffmpeg ] || ./build-ffmpeg.sh
APP="build/pkg/EKRadio.app"
rm -rf build/pkg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R channels.json logos AppIcon.icns build/licenses "$APP/Contents/Resources/"
cp build/ffmpeg "$APP/Contents/MacOS/"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -module-name EKRadio -target $arch-apple-macos14 App.swift Relay.swift -o build/EKRadio-$arch
done
lipo -create build/EKRadio-arm64 build/EKRadio-x86_64 -output "$APP/Contents/MacOS/EKRadio"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>EKRadio</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>local.ekradio</string>
<key>CFBundleName</key><string>EKRadio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>ko</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsForMedia</key><true/></dict>
</dict></plist>
P
codesign --force --sign - "$APP/Contents/MacOS/ffmpeg"
codesign --force --sign - "$APP"

# 설치 위치를 항상 /Applications로 고정한다. 그냥 두면 맥 어딘가에 있는 기존 EKRadio.app을 찾아 그 자리에 덮어쓴다.
pkgbuild --quiet --analyze --root build/pkg build/component.plist
plutil -replace 0.BundleIsRelocatable -bool NO build/component.plist
pkgbuild --quiet --root build/pkg --component-plist build/component.plist --install-location /Applications \
  --identifier local.ekradio.pkg --version $VERSION build/component.pkg
sed "s/VERSION/$VERSION/" installer/distribution.xml > build/distribution.xml
productbuild --quiet --distribution build/distribution.xml --package-path build --resources installer build/product.pkg
# 만든 사람의 맥 계정 이름이 파일 소유자로 남지 않게 그 정보만 빼고 다시 묶는다.
rm -rf build/flat && pkgutil --expand build/product.pkg build/flat && rm build/product.pkg
(cd build/flat && xar --compression none --prop-exclude=user --prop-exclude=group --prop-exclude=uid --prop-exclude=gid -cf ../EKRadio-$VERSION.pkg *)
rm -r build/flat
rm -rf build/EKRadio.app && mv "$APP" build/ && rm -r build/pkg
echo "완성: $PWD/build/EKRadio-$VERSION.pkg"
