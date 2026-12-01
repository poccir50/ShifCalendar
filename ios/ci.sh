#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
out="$root/build"
mkdir -p "$out"
project=( -project ios/ShiftMate.xcodeproj -scheme ShiftMate -derivedDataPath "$out/DerivedData" )
case "${1:-}" in
    test)
        xcodebuild -version
        xcrun --sdk iphoneos --show-sdk-version
        xcrun swiftc -swift-version 5 ios/Core/*.swift ios/Tests/main.swift -o "$out/shiftmate-tests"
        "$out/shiftmate-tests" ios/Core/calendar.json
        xcrun swiftc -target "$(uname -m)-apple-macos15.0" -swift-version 5 ios/Core/*.swift ios/App/SoundFiles.swift ios/AudioTests/main.swift -o "$out/sound-tests"
        "$out/sound-tests"
        ;;
    package)
        xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
        stage="$(mktemp -d)"
        trap 'rm -rf "$stage"' EXIT
        mkdir -p "$stage/Payload"
        ditto "$out/DerivedData/Build/Products/Release-iphoneos/ShiftMate.app" "$stage/Payload/ShiftMate.app"
        app="$stage/Payload/ShiftMate.app"
        test -x "$app/ShiftMate" && test -x "$app/PlugIns/AlarmWidget.appex/AlarmWidget"
        xcrun lipo "$app/ShiftMate" -verify_arch arm64
        xcrun lipo "$app/PlugIns/AlarmWidget.appex/AlarmWidget" -verify_arch arm64
        plutil -extract NSAlarmKitUsageDescription raw "$app/Info.plist"
        (cd "$stage" && /usr/bin/zip -q -r "$out/ShiftMate-2027-unsigned.ipa" Payload)
        unzip -tq "$out/ShiftMate-2027-unsigned.ipa"
        shasum -a 256 "$out/ShiftMate-2027-unsigned.ipa"
        ;;
    simulator)
        xcodebuild "${project[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' build
        udid="$(xcrun simctl list devices available -j | python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"]
for rt in sorted((s for s in d if ".iOS-" in s),key=lambda s:tuple(map(int,s.split(".iOS-")[-1].split("-"))),reverse=True):
 if int(rt.split(".iOS-")[-1].split("-")[0])>=26:
  matches=[p for p in d[rt] if p.get("isAvailable") and p["name"].startswith("iPhone")]
  if matches: print(matches[0]["udid"]); break')"
        test -n "$udid"
        xcrun simctl bootstatus "$udid" -b
        xcrun simctl install "$udid" "$out/DerivedData/Build/Products/Debug-iphonesimulator/ShiftMate.app"
        appid=com.poccir50.shiftmatealarm
        xcrun simctl launch "$udid" "$appid"
        sleep 5
        # terminate succeeds only if launch left a running application.
        xcrun simctl terminate "$udid" "$appid"
        echo "$udid" > "$out/simulator.udid"
        ;;
    ui)
        udid="$(cat "$out/simulator.udid")"
        xcodebuild "${project[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$udid" \
            -parallel-testing-enabled NO -resultBundlePath "$out/UITests.xcresult" test
        ;;
    *) exit 2 ;;
esac
