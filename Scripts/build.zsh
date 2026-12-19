#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if [[ "${1:-}" != --package-only ]]; then
  swift build -c release
fi
bin="$PWD/.build/release"
name="IDIA by IORA.app"
# Keep expanded bundles on a local volume. File Provider adds FinderInfo to
# .app and .appex directories in iCloud Drive after signing.
products="$HOME/Library/Caches/cc.idia.iora.mac/Build/Release"
if [[ "${1:-}" == --products ]]; then
    [[ -n "${2:-}" && "$2" == /* ]] || { echo "Expected absolute Xcode build path" >&2; exit 2; }
    products="$2"
fi
mkdir -p dist "$products"
stage="$(mktemp -d "${TMPDIR:-/private/tmp}/IDIA-app.XXXXXX")"
app="$stage/$name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Browser"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -RX Resources/Studio "$app/Contents/Resources/"
swift Scripts/Icon.swift "$stage/AppIcon.iconset"
iconutil --convert icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp -RX Browser/WebExtension Browser/setup.zsh "$app/Contents/Resources/Browser/"
for component in IDIA idia-host idia-mcp idia-hook; do
    cp -X "$bin/$component" "$app/Contents/MacOS/$component"
    # Strip local linker records from the packaged copy before signing.
    /usr/bin/strip -S -x "$app/Contents/MacOS/$component"
    [[ "$component" == IDIA ]] && continue
    codesign --force --sign "${IDIA_SIGN_IDENTITY:--}" "$app/Contents/MacOS/$component"
done
/bin/zsh Browser/embed-safari.zsh "$app" "$bin"
codesign --force --sign "${IDIA_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --deep "$app"
archive="IDIA-by-IORA-macOS.zip"
ditto -c -k --norsrc --keepParent "$app" "$stage/$archive"
if [[ -d "$products/$name" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$products/$name/Contents/Info.plist")" == cc.idia.iora.mac ]] || exit 3
    mv "$products/$name" "$stage/Previous.app"
fi
ditto --norsrc "$app" "$products/$name"
codesign --verify --strict --deep "$products/$name"
mv -f "$stage/$archive" "dist/$archive"
echo "Ready: $products/$name"
echo "Archive: $PWD/dist/$archive"
