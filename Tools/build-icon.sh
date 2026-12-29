#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output=${1:?Supply a temporary output directory}
source_png=Brand/Concepts/A.png
iconset="$output/NotchPlay.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        px=$((size * scale))
        /usr/bin/sips -z "$px" "$px" "$source_png" --out "$iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
/usr/bin/iconutil -c icns "$iconset" -o "$output/NotchPlay.icns"
