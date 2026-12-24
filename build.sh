#!/bin/bash
# Builds Bearing with just Xcode's command line tools. No paid developer account needed.
# ./build.sh [--open] [--dmg] [--test]
set -euo pipefail
cd "$(dirname "$0")"
V=2.10.0
A="/Applications/Bearing.app"
B="build/Bearing"
mkdir -p build
# Google sign-in client. Kept out of the public repo, so only builds with google-client.local can sign in.
GOOGLE_ID=""; GOOGLE_SECRET=""
[ -f google-client.local ] && . ./google-client.local
echo "enum GoogleClient { static let id = \"$GOOGLE_ID\", secret = \"$GOOGLE_SECRET\" }" > build/GoogleClient.swift
# macOS 14 and later; Liquid Glass shows on 26+. Release DMGs also carry an Intel slice for older Macs.
SW="swiftc -O -parse-as-library -swift-version 5 -module-name Bearing Sources/*.swift iOS/Shared/Shared.swift build/GoogleClient.swift"
# Siri and Shortcuts read their actions from metadata that Xcode normally makes; swiftc needs these flags for it.
echo '["AnyResolverProviding","AppEntity","AppEnum","AppExtension","AppIntent","AppIntentsPackage","AppShortcutProviding","AppShortcutsProvider","AppUnionValue","AppUnionValueCasesProviding","DynamicOptionsProvider","EntityQuery","ExtensionPointDefining","IntentValueQuery","Resolver","TransientEntity","_AssistantIntentsProvider","_GenerativeFunctionExtractable","_IntentValueRepresentable"]' > build/protocols.json
$SW -wmo -target arm64-apple-macos14 -o "$B" -emit-const-values-path build/Bearing.swiftconstvalues -Xfrontend -const-gather-protocols-file -Xfrontend build/protocols.json
if [[ " $* " == *" --dmg "* ]]; then $SW -target x86_64-apple-macos14 -o "$B-x86"; lipo -create "$B" "$B-x86" -output "$B-u"; mv "$B-u" "$B"; rm "$B-x86"; fi

rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
cp "$B" "$A/Contents/MacOS/Bearing"
[ -d Resources/Music ] && cp -R Resources/Music "$A/Contents/Resources/"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$A/Contents/Resources/"
[ -f Resources/Assets.car ] && cp Resources/Assets.car "$A/Contents/Resources/"
cp web/app/{trackers,coach,themes,pluginlib}.js web/app/plugin.html "$A/Contents/Resources/"
node tools/strings.mjs; cp -R build/strings/*.lproj "$A/Contents/Resources/"   # the interface in other languages
cat > "$A/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.tapariapurv.bearing</string>
<key>CFBundleName</key><string>Bearing</string>
<key>CFBundleExecutable</key><string>Bearing</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>fr</string><string>de</string><string>hi</string></array>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Bearing</string><key>CFBundleURLSchemes</key><array><string>bearing</string></array></dict></array>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>CFBundleVersion</key><string>$V</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSRemindersFullAccessUsageDescription</key><string>Bearing can bring in your reminders as tasks.</string>
<key>NSLocationUsageDescription</key><string>Bearing reminds you about a task when you arrive at its place.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Bearing shows your calendar and saves time blocks to it.</string>
<key>NSMicrophoneUsageDescription</key><string>Bearing records your voice notes and brain dumps.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Bearing turns your voice notes into text on this Mac.</string>
<key>NSAppleEventsUsageDescription</key><string>Bearing plays and pauses Spotify or Apple Music during focus sessions.</string>
</dict></plist>
EOF
ls "$PWD"/Sources/*.swift "$PWD/iOS/Shared/Shared.swift" > build/sources.txt; echo "$PWD/build/Bearing.swiftconstvalues" > build/constvalues.txt
sed -i '' -E "s#\"file\" *: *\"(Sources|iOS)/#\"file\": \"$PWD/\1/#" build/Bearing.swiftconstvalues   # the tool only matches full paths
xcrun appintentsmetadataprocessor --output "$A/Contents/Resources" --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" --module-name Bearing \
  --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" --platform-family macOS --deployment-target 14.0 \
  --target-triple arm64-apple-macos14 --source-file-list build/sources.txt --swift-const-vals-list build/constvalues.txt --force --quiet-warnings > build/appintents.log 2>&1 || { cat build/appintents.log; exit 1; }
[ -f "$A/Contents/Resources/Metadata.appintents/extract.actionsdata" ] || { cat build/appintents.log; echo "No Shortcuts metadata"; exit 1; }
# Desktop widgets: an Xcode-built extension inside the app, sharing a team-prefixed app group.
(cd iOS && xcodegen generate -q && xcodebuild -project Bearing.xcodeproj -scheme BearingMacWidgets -configuration Release -derivedDataPath ../build/xc CODE_SIGNING_ALLOWED=NO ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO -quiet build) || exit 1
mkdir -p "$A/Contents/PlugIns"; rm -rf "$A/Contents/PlugIns/BearingWidgets.appex"
cp -R build/xc/Build/Products/Release/BearingWidgets.appex "$A/Contents/PlugIns/"
# A stable identity keeps Keychain and firewall approvals across rebuilds; ad-hoc signing makes macOS ask again every build.
ID=${ID:-$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | sed 's/.*"\(.*\)"/\1/')}
codesign -fs "${ID:--}" --entitlements iOS/Widgets/MacWidgets.entitlements "$A/Contents/PlugIns/BearingWidgets.appex"
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>com.apple.security.application-groups</key><array><string>9556SWHS6Q.com.tapariapurv.bearing</string></array></dict></plist>' > build/app.entitlements
codesign -fs "${ID:--}" --entitlements build/app.entitlements "$A"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$A"

for arg in "$@"; do case "$arg" in
  --test) "$A/Contents/MacOS/Bearing" --selftest ;;
  --open) pkill -x Bearing || true; open "$A" ;;
  --dmg)
    S=build/dmg; rm -rf "$S" build/Bearing.dmg; mkdir -p "$S"
    ditto "$A" "$S/Bearing.app"; ln -s /Applications "$S/Applications"
    hdiutil create -volname Bearing -srcfolder "$S" -fs HFS+ -format UDZO build/Bearing.dmg >/dev/null
    rm -rf "$S"; echo build/Bearing.dmg ;;
esac; done
