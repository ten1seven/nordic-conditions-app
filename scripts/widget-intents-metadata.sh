#!/usr/bin/env bash
# Writes the widget's App Intents metadata (Metadata.appintents) into the directory given, normally the appex's
# Contents/Resources. Xcode makes this bundle during its builds; SwiftPM doesn't, and without it the widget can't
# be configured (no "Edit Widget"). Expects NordicCore already built by `swift build -c release`.
# Usage: scripts/widget-intents-metadata.sh <NordicCore.swiftmodule dir> <widget binary> <output dir>
set -euo pipefail
cd "$(dirname "$0")/.."
MODULES="$1" BINARY="$2" OUT="$3"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TOOLCHAIN="$(cd "$(dirname "$(xcrun --find swiftc)")/../.." && pwd)"
XCODE_BUILD="$(xcodebuild -version | awk '/Build version/ { print $3 }')"

# The protocols whose conformances the compiler records as constant values: Xcode's list.
cat > "$WORK/protocols.json" <<'JSON'
["AnyResolverProviding","AppEntity","AppEnum","AppExtension","AppIntent","AppIntentsPackage","AppShortcutProviding","AppShortcutsProvider","AppUnionValue","AppUnionValueCasesProviding","DynamicMigration_v1","DynamicOptionsProvider","EntityQuery","ExtensionPointDefining","IntentValueQuery","Resolver","StaticMigration_v1","TransientEntity","_AssistantIntentsProvider","_GenerativeFunctionExtractable","_IntentValueRepresentable"]
JSON
SOURCES=("$PWD"/Sources/NordicWidget/*.swift)
printf '%s\n' "${SOURCES[@]}" > "$WORK/sources.txt"

# A type-check-only pass over the widget's sources, just to get those values.
xcrun swiftc -typecheck -wmo -parse-as-library -module-name NordicWidget -swift-version 5 -application-extension \
    -target arm64-apple-macos15.0 -sdk "$SDK" -I "$MODULES" \
    -emit-const-values-path "$WORK/NordicWidget.swiftconstvalues" \
    -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json" \
    "${SOURCES[@]}"
echo "$WORK/NordicWidget.swiftconstvalues" > "$WORK/constvalues.txt"

mkdir -p "$OUT"
xcrun appintentsmetadataprocessor --output "$OUT" --toolchain-dir "$TOOLCHAIN" --module-name NordicWidget \
    --sdk-root "$SDK" --xcode-version "$XCODE_BUILD" --platform-family macOS --deployment-target 15.0 \
    --target-triple arm64-apple-macos15.0 --binary-file "$BINARY" \
    --source-file-list "$WORK/sources.txt" --swift-const-vals-list "$WORK/constvalues.txt" --force --quiet-warnings

if ! grep -q SelectCenterIntent "$OUT/Metadata.appintents/extract.actionsdata"; then
    echo "error: the widget's App Intents metadata is missing SelectCenterIntent" >&2
    exit 1
fi
