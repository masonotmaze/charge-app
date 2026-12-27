#!/bin/bash
# Builds Charge.ipa, unsigned: sign it with your own certificate. Needs a Mac with Xcode 26 or newer (GitHub's have it).
#   ./build-ipa.sh        the IPA for a real iPhone
#   ./build-ipa.sh sim    Charge.app for the simulator
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = sim ]; then SDK=iphonesimulator; TARGET=arm64-apple-ios26.0-simulator; OUT=build/sim; else SDK=iphoneos; TARGET=arm64-apple-ios26.0; OUT=build/Payload; fi
APP="$OUT/Charge.app"; rm -rf "$OUT"; mkdir -p "$APP"
xcrun -sdk $SDK swiftc -parse-as-library -O -whole-module-optimization -swift-version 5 -module-name Charge -target $TARGET *.swift -o "$APP/Charge" 2> build/swift.log || {
  cat build/swift.log
  # Shows the compiler's errors on the run's page as well
  grep -E '\.swift:[0-9]+:[0-9]+: error' build/swift.log | sort -u | head -10 | sed -E 's/^(.*\.swift):([0-9]+):([0-9]+): error: (.*)$/::error file=\1,line=\2,col=\3::\4/'
  exit 1
}
cp Info.plist "$APP/Info.plist"; cp denali.jpg kobuk.jpg Fredoka_*.ttf Fredoka-LICENSE.txt "$APP/"
mkdir -p build/Assets.xcassets/AppIcon.appiconset
echo '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp icon.png build/Assets.xcassets/AppIcon.appiconset/
xcrun actool build/Assets.xcassets --compile "$APP" --platform $SDK --minimum-deployment-target 26.0 --target-device iphone --app-icon AppIcon --output-partial-info-plist build/icon.plist > build/actool.log
/usr/libexec/PlistBuddy -c "Merge build/icon.plist" "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string $([ $SDK = iphoneos ] && echo iPhoneOS || echo iPhoneSimulator)" -c "Add :DTPlatformName string $SDK" -c "Add :DTSDKName string $SDK$(xcrun --sdk $SDK --show-sdk-version)" "$APP/Info.plist"
plutil -convert binary1 "$APP/Info.plist"
if [ $SDK = iphoneos ]; then (cd build && rm -f Charge.ipa && zip -qry Charge.ipa Payload && unzip -l Charge.ipa); else codesign -s - "$APP"; fi
