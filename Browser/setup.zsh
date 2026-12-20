#!/bin/zsh
# Prepare just the browser chosen in IORA. No profile, settings or extension database edits.
set -euo pipefail
umask 077
browser=${1:-}
host=${2:-}
if [[ "$host" != /* || ! -x "$host" || ! -f "$host" ]]; then
  print -u2 'IORA native host is missing. Install the app and try again.'
  exit 2
fi
case "$browser" in
  chrome) profile="Google/Chrome" ;;
  edge) profile="Microsoft Edge" ;;
  opera) profile="com.operasoftware.Opera" ;;
  firefox) profile="Mozilla" ;;
  *) print -u2 'Choose chrome, edge, opera or firefox.'; exit 2 ;;
esac

support="$HOME/Library/Application Support"
# Keep the path already registered for unpacked extensions.
destination="$support/IDIA by IORA/Browser/$browser"
registration="$support/$profile/NativeMessagingHosts"
name="cc.idia.iora.review"
mkdir -p "$destination" "$registration"
source_dir="${0:A:h}/WebExtension"
for file in "$source_dir"/*(.); do
  /usr/bin/install -m 600 "$file" "$destination/${file:t}"
done
manifest="$destination/manifest.json"
/usr/bin/plutil -convert xml1 "$manifest"
temp=$(/usr/bin/mktemp "$registration/.idia.XXXXXX")
trap '/bin/rm -f "$temp"' EXIT
/usr/bin/plutil -create xml1 "$temp"
/usr/bin/plutil -insert name -string "$name" "$temp"
/usr/bin/plutil -insert path -string "$host" "$temp"
/usr/bin/plutil -insert type -string stdio "$temp"
/usr/bin/plutil -insert description -string 'IORA local review' "$temp"
if [[ "$browser" == firefox ]]; then
  /usr/bin/plutil -remove key "$manifest"
  /usr/bin/plutil -replace background -json '{"scripts":["background.js"]}' "$manifest"
  /usr/bin/plutil -insert browser_specific_settings -json '{"gecko":{"id":"review@idia.cc","strict_min_version":"121.0","data_collection_permissions":{"required":["none"]}}}' "$manifest"
  /usr/bin/plutil -insert allowed_extensions -json '["review@idia.cc"]' "$temp"
else
  /usr/bin/plutil -insert allowed_origins -json '["chrome-extension://landnbnnjmhnemmafemjhbjjiihnndef/"]' "$temp"
fi
/usr/bin/plutil -convert json "$manifest"
/usr/bin/plutil -convert json "$temp"
/bin/mv -f "$temp" "$registration/$name.json"
print -r -- "$destination"
