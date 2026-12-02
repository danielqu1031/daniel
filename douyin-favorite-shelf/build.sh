#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/抖音收藏家.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp Resources/{Seed.json,scan.js,ownPosts.js} "$app/Contents/Resources/"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" -module-cache-path "${TMPDIR:-/tmp}/favorite-shelf-swift" Sources/*.swift -o "$app/Contents/MacOS/FavoriteShelf"
codesign --force --sign - "$app"
echo "$PWD/$app"
