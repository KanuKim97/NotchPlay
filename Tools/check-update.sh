#!/bin/bash
# macOS checks a new installation against the previously authorized requirement.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 old.app new.app" >&2
    exit 2
fi
source "$(dirname "$0")/signing.sh"
for app in "$1" "$2"; do
    verify_notchplay "$app"
done
/usr/bin/codesign --verify --strict -R="$(designated_requirement "$1")" "$2"
/usr/bin/codesign --verify --strict -R="$(designated_requirement "$2")" "$1"
hash() {
    /usr/bin/codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'
}
old=$(hash "$1")
new=$(hash "$2")
if [[ -z "$old" || -z "$new" || "$old" == "$new" ]]; then
    echo "검증하려면 서로 다른 두 빌드가 필요합니다." >&2
    exit 1
fi
printf 'Previous CDHash %s\nNew CDHash      %s\nSame identity   %s\n' "$old" "$new" "$requirement"
