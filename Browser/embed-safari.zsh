#!/bin/zsh
# Compile against the same modules and object files as the installed app, before signing it.
set -euo pipefail
source_dir="${0:A:h}"
app=${1:A}
bin=${2:A}
contents="$app/Contents/PlugIns/IDIA Safari.appex/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources"
/bin/cp "$source_dir/Safari/Info.plist" "$contents/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
  if version=$(/usr/bin/plutil -extract "$key" raw "$app/Contents/Info.plist" 2>/dev/null); then
    /usr/bin/plutil -replace "$key" -string "$version" "$contents/Info.plist"
  fi
done
/bin/cp "$source_dir/WebExtension/"*(.) "$resources/"
manifest="$resources/manifest.json"
/usr/bin/plutil -convert xml1 "$manifest"
/usr/bin/plutil -remove key "$manifest"
/usr/bin/plutil -replace background -json '{"scripts":["background.js"],"persistent":false}' "$manifest"
/usr/bin/plutil -convert json "$manifest"
if [[ -e "$bin/IDIACore.o" ]]; then
  swift_modules="$bin"
  objects=("$bin/IDIACore.o" "$bin/IDIAFiles.o")
else
  swift_modules="$bin/Modules"
  objects=("$bin"/IDIACore.build/*.swift.o "$bin"/IDIAFiles.build/*.swift.o)
fi
/usr/bin/xcrun swiftc -O -parse-as-library -application-extension -D IDIA_SAFARI -module-name IDIASafari \
  -target "$(/usr/bin/uname -m)-apple-macosx14.0" -I "$swift_modules" \
  "$source_dir/../Sources/IDIAHost/Module.swift" "$source_dir/Safari/Handler.swift" \
  "${objects[@]}" \
  -Xlinker -e -Xlinker _NSExtensionMain -framework SafariServices -framework Foundation -lz \
  -o "$contents/MacOS/IDIASafari"
/usr/bin/strip -S -x "$contents/MacOS/IDIASafari"
/usr/bin/codesign --force --sign "${IDIA_SIGN_IDENTITY:--}" --entitlements "$source_dir/Safari/Safari.entitlements" "$contents:h"
