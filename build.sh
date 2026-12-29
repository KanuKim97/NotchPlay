#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Tools/signing.sh
installed="$HOME/Applications/NotchPlay.app"
if ! /usr/bin/security find-identity -p codesigning | grep -F "$identity" >/dev/null; then
    echo "키체인에서 고정된 NotchPlay 서명 키를 찾지 못했습니다. 임시 서명 없이 중단합니다." >&2
    exit 1
fi
if [[ -d "$installed" ]]; then
    current=$(/usr/bin/codesign -dv "$installed" 2>&1)
    # Permit the initial transition from the original ad hoc installation.
    if ! grep -qx 'Signature=adhoc' <<< "$current"; then
        verify_notchplay "$installed"
    fi
fi
output=$(mktemp -d "${TMPDIR:-/tmp}/NotchPlay.XXXXXXXX")
app="$output/NotchPlay.app"
bash Tools/package-app.sh "$output" "$(uname -m)"
/usr/bin/codesign --force --sign "$identity" --timestamp=none "$app"
verify_notchplay "$app"
ditto -c -k --norsrc --keepParent "$app" "$output/NotchPlay.zip"
mv "$output/NotchPlay.zip" NotchPlay.zip
echo "$app"
if [[ "${1:-}" == "--run" ]]; then
    swift -module-cache-path "$PWD/.build/modules" Tools/install.swift "$app" "$installed"
    verify_notchplay "$installed"
    open "$installed"
fi
