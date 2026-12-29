#!/bin/bash
# Compile and populate an unsigned bundle in a fresh staging directory.
set -euo pipefail
cd "$(dirname "$0")/.."
output=$(cd "$1" && pwd)
arch=$2
app="$output/NotchPlay.app"
[[ ! -e "$app" ]] || exit 2
mkdir -p .build
mkdir -p "$app/Contents/"{MacOS,Resources}
swiftc -O -swift-version 6 -target "$arch-apple-macos14.0" -module-cache-path "$PWD/.build/modules" Sources/*.swift -o "$app/Contents/MacOS/NotchPlay"
/usr/bin/python3 -c 'from pathlib import Path; import json; print(Path("Browser/setup.html").read_text().replace("__SCRIPT__",json.dumps(Path("Browser/send.js").read_text())))' > "$app/Contents/Resources/NotchPlay-Setup.html"
cp -X LICENSE NOTICE Sunset.mp4 "$app/Contents/Resources/"
bash Tools/build-icon.sh "$output"
cp -X "$output/NotchPlay.icns" "$app/Contents/Resources/"
cp -X Info.plist "$app/Contents/"
