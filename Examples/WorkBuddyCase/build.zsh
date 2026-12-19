#!/bin/zsh
set -euo pipefail
umask 077
here="${0:A:h}"
root="${here:h:h}"
out="${1:-}"
[[ $# == 1 && "$out" == /* && -d "${out:h}" && ! -e "$out" && ! -L "$out" ]] || {
    print -u2 '请提供尚未使用的二进制绝对输出路径。'
    exit 2
}
stage=$(mktemp -d "${TMPDIR:-/private/tmp}/IDIA-case-build.XXXXXXXX")
trap '/bin/rm -rf "$stage"' EXIT
bin="$root/.build/release"
opts=(-module-cache-path "$stage/cache" -O -parse-as-library)
if [[ ! -f "$bin/libIDIAFiles.a" || ! -f "$bin/libIDIACore.a" ]]; then
    bin="$stage"
    xcrun swiftc "${opts[@]}" -emit-library -static -emit-module -module-name IDIACore -emit-module-path "$bin/IDIACore.swiftmodule" "$root"/Sources/IDIACore/*.swift -o "$bin/libIDIACore.a"
    xcrun swiftc "${opts[@]}" -I "$bin" -emit-library -static -emit-module -module-name IDIAFiles -emit-module-path "$bin/IDIAFiles.swiftmodule" "$root"/Sources/IDIAFiles/*.swift -o "$bin/libIDIAFiles.a"
fi
# Reuse the project's internal, bounded ZIP reader and writer without changing its visibility.
{ print 'import IDIAFiles'; cat "$root/Sources/IDIAFiles/OfficeArchive.swift"; } > "$stage/CaseArchive.swift"
xcrun swiftc "${opts[@]}" -I "$bin" "$here/CaseServer.swift" "$stage/CaseArchive.swift" "$bin/libIDIAFiles.a" "$bin/libIDIACore.a" -lz -o "$stage/idia-case"
cp -n "$stage/idia-case" "$out"
chmod 700 "$out"
