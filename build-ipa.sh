#!/bin/bash
# Builds Charge.ipa, unsigned: sign it with your own certificate. Needs a Mac with Xcode 26 or newer (GitHub's have it).
#   bash build-ipa.sh        the IPA for a real iPhone, a second one that asks its signer for Apple Health, and a third with the widgets as well
#   bash build-ipa.sh sim    Charge.app for the simulator
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = sim ]; then SDK=iphonesimulator; TARGET=arm64-apple-ios26.0-simulator; OUT=build/sim; else SDK=iphoneos; TARGET=arm64-apple-ios26.0; OUT=build/Payload; fi
# The simulator looks for entitlements inside the program itself. HEALTH=no leaves Apple Health out there.
EXTRA=""; if [ $SDK = iphonesimulator ] && [ "${HEALTH:-yes}" = yes ]; then EXTRA="-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker Widget/Sim.entitlements"; fi
APP="$OUT/Charge.app"; rm -rf "$OUT"; mkdir -p "$APP"
compile() {
  xcrun -sdk $SDK swiftc -parse-as-library -O -whole-module-optimization -swift-version 5 -target $TARGET $EXTRA "$@" 2> build/swift.log || {
    cat build/swift.log
    # Shows the compiler's errors on the run's page as well
    grep -E '\.swift:[0-9]+:[0-9]+: error' build/swift.log | sort -u | head -10 | sed -E 's/^(.*\.swift):([0-9]+):([0-9]+): error: (.*)$/::error file=\1,line=\2,col=\3::\4/'
    exit 1
  }
}
compile -module-name Charge App/*.swift -o "$APP/Charge"
cp App/Info.plist "$APP/Info.plist"; cp Assets/{*.jpg,*.ttf,Outfit-LICENSE.txt} "$APP/"
mkdir -p build/Assets.xcassets/AppIcon.appiconset
echo '{"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/Contents.json
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > build/Assets.xcassets/AppIcon.appiconset/Contents.json
cp Assets/icon.png build/Assets.xcassets/AppIcon.appiconset/
xcrun actool build/Assets.xcassets Widget/Themes.xcassets --compile "$APP" --platform $SDK --minimum-deployment-target 26.0 --target-device iphone --app-icon AppIcon --output-partial-info-plist build/icon.plist > build/actool.log
/usr/libexec/PlistBuddy -c "Merge build/icon.plist" "$APP/Info.plist"
finish() {
  /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" -c "Add :CFBundleSupportedPlatforms:0 string $([ $SDK = iphoneos ] && echo iPhoneOS || echo iPhoneSimulator)" -c "Add :DTPlatformName string $SDK" -c "Add :DTSDKName string $SDK$(xcrun --sdk $SDK --show-sdk-version)" "$1"
  plutil -convert binary1 "$1"
}
finish "$APP/Info.plist"

# The widgets are a program of their own inside the app. Its version has to match the app's.
EXT=build/ChargeWidgets.appex; rm -rf "$EXT"; mkdir -p "$EXT"
compile -module-name ChargeWidgets -application-extension -Xlinker -e -Xlinker _NSExtensionMain Widget/*.swift App/Live.swift App/Glance.swift App/Style.swift -o "$EXT/ChargeWidgets"
cp Widget/Info.plist Assets/*.ttf "$EXT/"
for k in CFBundleShortVersionString CFBundleVersion; do /usr/libexec/PlistBuddy -c "Set :$k $(/usr/libexec/PlistBuddy -c "Print :$k" App/Info.plist)" "$EXT/Info.plist"; done
xcrun actool Widget/Themes.xcassets --compile "$EXT" --platform $SDK --minimum-deployment-target 26.0 --target-device iphone --output-partial-info-plist build/themes.plist > build/actool.log
finish "$EXT/Info.plist"
add_widgets() { mkdir -p "$APP/PlugIns"; cp -R "$EXT" "$APP/PlugIns/"; codesign -f -s - "$APP/PlugIns/ChargeWidgets.appex"; }

if [ $SDK = iphonesimulator ]; then add_widgets; codesign -s - "$APP"; exit; fi
(cd build && rm -f Charge.ipa Charge-health.ipa Charge-widgets.ipa && zip -qry Charge.ipa Payload && unzip -l Charge.ipa)
# Some signing tools only add HealthKit if the app already asks for it. This copy does, so it needs a profile that has it.
codesign -s - --entitlements App/Charge.entitlements "$APP"
(cd build && zip -qry Charge-health.ipa Payload)
# If a certificate can't sign the widgets, the two copies above still install.
add_widgets
codesign -f -s - --entitlements App/Charge.entitlements "$APP"
(cd build && zip -qry Charge-widgets.ipa Payload && unzip -l Charge-widgets.ipa)
