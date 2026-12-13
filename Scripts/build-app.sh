#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swift-cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$SWIFTPM_MODULECACHE_OVERRIDE" build
configuration=${1:-release}
binary_dir=$(swift build --disable-sandbox -c "$configuration" --show-bin-path)
swift build --disable-sandbox -c "$configuration"

staging=$(mktemp -d "$PWD/build/.bundle.XXXXXX")
trap 'rm -rf "$staging"' EXIT
app="$PWD/build/Apex Control.app"
candidate="$staging/Apex Control.app"
mkdir -p "$candidate/Contents/MacOS" "$candidate/Contents/Resources"
cp Scripts/Info.plist "$candidate/Contents/Info.plist"
cp Scripts/Apex.icns "$candidate/Contents/Resources/"
cp "$binary_dir/ApexControl" "$binary_dir/apexctl" "$candidate/Contents/MacOS/"
codesign --force --sign - --identifier com.apexcontrol.cli "$candidate/Contents/MacOS/apexctl"
codesign --force --sign - "$candidate"
codesign --verify --strict --deep "$candidate"
if [ -e "$app" ]; then mv "$app" "$staging/previous.app"; fi
if ! mv "$candidate" "$app"; then
    if [ -e "$staging/previous.app" ]; then mv "$staging/previous.app" "$app"; fi
    exit 1
fi
printf '%s\n' "$app"
