#!/usr/bin/env bash
# Builds "Nordic Conditions.app" into ./build. Pass --install to copy it to /Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")/.."

# SwiftPM records the deployment target (15.0) as the SDK version in the binary. macOS uses that number to
# decide which system look an app gets, so a "15.0 SDK" app keeps the older, less rounded window corners.
# Record the SDK actually used, as Xcode does.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
LINK_SDK=(-Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$SDK_VERSION")
# Universal, so it runs on Intel Macs too.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release --product NordicConditions "${ARCHS[@]}" "${LINK_SDK[@]}"
swift build -c release --product NordicWidget "${ARCHS[@]}" "${LINK_SDK[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path "${LINK_SDK[@]}")"

APP="build/Nordic Conditions.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/NordicConditions" "$APP/Contents/MacOS/NordicConditions"
# Sparkle (auto-updates). ditto keeps the framework's symlinks intact.
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# WeatherKit is a restricted entitlement: it needs a Developer ID provisioning profile for this bundle id,
# embedded in the app, and a Developer ID signature. Without the profile, sign ad-hoc and leave WeatherKit
# out (the app then falls back to Open-Meteo / NWS). Signing a restricted entitlement without a matching
# profile would stop the app from launching at all.
PROFILE="Resources/embedded.provisionprofile"
if [[ -f "$PROFILE" ]]; then
    PLIST="$(mktemp)"
    security cms -D -i "$PROFILE" > "$PLIST"
    TEAM="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$PLIST")"
    BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"
    PROFILE_APP_ID="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$PLIST" 2>/dev/null || true)"
    rm -f "$PLIST"
    if [[ "$PROFILE_APP_ID" != "$TEAM.$BUNDLE_ID" ]]; then
        echo "error: $PROFILE is for '$PROFILE_APP_ID', not '$TEAM.$BUNDLE_ID'" >&2
        exit 1
    fi
    cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"

    # The desktop widget: a sandboxed WidgetKit extension that reads what the app writes to their shared,
    # Team-ID-prefixed App Group (macOS needs no profile for those). Only in signed builds, since an
    # ad-hoc app can't hold the App Group entitlement.
    GROUP="$TEAM.$BUNDLE_ID"
    if ! grep -q "appGroup = \"$GROUP\"" Sources/NordicCore/WidgetSnapshot.swift; then
        echo "error: WidgetSnapshot.appGroup in Sources/NordicCore/WidgetSnapshot.swift must be \"$GROUP\"" >&2
        exit 1
    fi
    APPEX="$APP/Contents/PlugIns/NordicWidget.appex"
    mkdir -p "$APPEX/Contents/MacOS"
    cp "$BIN/NordicWidget" "$APPEX/Contents/MacOS/NordicWidget"
    cp Resources/Widget-Info.plist "$APPEX/Contents/Info.plist"
    # Its center picker needs the App Intents metadata Xcode would generate.
    scripts/widget-intents-metadata.sh "$BIN" "$BIN/NordicWidget" "$APPEX/Contents/Resources" >/dev/null
    for key in CFBundleShortVersionString CFBundleVersion; do
        /usr/libexec/PlistBuddy -c "Set :$key $(/usr/libexec/PlistBuddy -c "Print :$key" Resources/Info.plist)" "$APPEX/Contents/Info.plist"
    done
    WIDGET_ENTITLEMENTS="$(mktemp).plist"
    cat > "$WIDGET_ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <true/>
    <key>com.apple.security.application-groups</key>
    <array><string>$GROUP</string></array>
</dict>
</plist>
PLIST

    ENTITLEMENTS="$(mktemp).plist"
    cat > "$ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.application-identifier</key>
    <string>$TEAM.$BUNDLE_ID</string>
    <key>com.apple.developer.team-identifier</key>
    <string>$TEAM</string>
    <key>com.apple.developer.weatherkit</key>
    <true/>
    <key>com.apple.security.application-groups</key>
    <array><string>$GROUP</string></array>
</dict>
</plist>
PLIST
    IDENTITY="$(security find-identity -v -p codesigning | grep "Developer ID Application" | grep "($TEAM)" | head -1 | awk '{print $2}')"
    if [[ -z "$IDENTITY" ]]; then
        echo "error: no Developer ID Application certificate for team $TEAM in the keychain" >&2
        exit 1
    fi
    # Sign inside-out, as Sparkle's docs describe for apps outside the sandbox: its helpers, then the
    # framework, then the app. --timestamp is required for notarization.
    SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
    SIGN=(codesign --force --options runtime --timestamp --sign "$IDENTITY")
    "${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
    "${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
    "${SIGN[@]}" "$SPARKLE/Autoupdate"
    "${SIGN[@]}" "$SPARKLE/Updater.app"
    "${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
    "${SIGN[@]}" --entitlements "$WIDGET_ENTITLEMENTS" "$APPEX"
    "${SIGN[@]}" --entitlements "$ENTITLEMENTS" "$APP"
    rm -f "$ENTITLEMENTS" "$WIDGET_ENTITLEMENTS"
    echo "Signed with Developer ID, WeatherKit and the desktop widget"
else
    codesign --force --deep --sign - "$APP"
    echo "warning: no $PROFILE, so signed ad-hoc without WeatherKit (weather falls back to Open-Meteo / NWS)"
fi
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    DEST="/Applications/Nordic Conditions.app"
    # Quit a running copy so the new build replaces it cleanly.
    pkill -x NordicConditions 2>/dev/null && sleep 1 || true
    rm -rf "$DEST"
    cp -R "$APP" /Applications/
    echo "Installed to $DEST"
    open "$DEST"
fi
