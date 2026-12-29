#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source Tools/release.conf
fail() { echo "$*" >&2; exit 1; }
mode=${1:-}
DEVELOPER_ID=${DEVELOPER_ID:-}
NOTARY_PROFILE=${NOTARY_PROFILE:-}
bundle=$release_id
folder=release
volume="NotchPlay $version"
name="NotchPlay-$version-$build_number-arm64"
scheme=notchplay
case "$mode" in
    --preview)
        source Tools/signing.sh
        security find-identity -p codesigning | grep -F "$identity" >/dev/null ||
            fail "고정 로컬 서명 인증서가 없습니다."
        bundle="$release_id.preview"
        scheme=notchplay-preview
        folder=preview
        volume="NotchPlay Preview"
        name="$name-LOCAL-ONLY"
        signing=(--sign "$identity" --timestamp=none)
        ;;
    --check|--notarize)
        xcrun --find notarytool >/dev/null
        xcrun --find stapler >/dev/null
        identities=$(security find-identity -v -p codesigning | awk -F'"' '$2 ~ /^Developer ID Application: / {print $2}')
        [[ -n "$identities" ]] || fail "유효한 Developer ID Application 인증서와 개인 키가 필요합니다."
        [[ -n "$DEVELOPER_ID" ]] || fail "DEVELOPER_ID에 인증서 전체 이름을 지정하세요."
        grep -Fx "$DEVELOPER_ID" <<<"$identities" >/dev/null || fail "지정한 Developer ID가 유효하지 않습니다."
        [[ "$DEVELOPER_ID" =~ \(([A-Z0-9]{10})\)$ ]] || fail "인증서 팀 ID 확인 실패"
        team=${BASH_REMATCH[1]}
        [[ -n "$NOTARY_PROFILE" ]] || fail "NOTARY_PROFILE에 키체인 프로필 이름을 지정하세요."
        xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" --output-format json >/dev/null
        if [[ "$mode" == --check ]]; then echo "Developer ID 및 공증 프로필 확인 완료"; exit 0; fi
        signing=(--sign "$DEVELOPER_ID" --timestamp)
        ;;
    *) echo "Usage: ./release.sh --preview | --check | --notarize" >&2; exit 2 ;;
esac

mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
mount="$work/volume"
stage="$work/content"
app="$work/NotchPlay.app"
dmg="$work/$name.dmg"
out="$PWD/dist/$folder/$name"
mounted=no
cleanup() {
    if [[ "$mounted" == yes ]]; then hdiutil detach "$mount" >/dev/null || return 1; fi
}
trap cleanup EXIT
echo "빌드 작업 폴더 $work"
if [[ "$mode" == --notarize && -e "$out" ]]; then fail "동일한 배포 빌드가 있습니다. 빌드 번호를 확인하세요."; fi
bash Tools/package-app.sh "$work" arm64
plist="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$bundle" "$plist"
plutil -replace CFBundleShortVersionString -string "$version" "$plist"
plutil -replace CFBundleVersion -string "$build_number" "$plist"
plutil -replace CFBundleURLTypes.0.CFBundleURLName -string "$bundle.handoff" "$plist"
plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes.0 -string "$scheme" "$plist"
plutil -lint "$plist"
sed -i '' "s|notchplay-dev://play|$scheme://play|g" "$app/Contents/Resources/NotchPlay-Setup.html"
codesign --force --options runtime "${signing[@]}" "$app"
verify_signature() {
    local details
    codesign --verify --strict --verbose=2 "$1"
    details=$(codesign -dvv "$1" 2>&1)
    if [[ "$mode" == --preview ]]; then
        codesign --verify --strict -R="certificate leaf = H\"$identity\"" "$1"
    else
        grep -Fx "TeamIdentifier=$team" <<<"$details" >/dev/null || fail "서명 팀이 다릅니다."
        grep -F 'Timestamp=' <<<"$details" >/dev/null || fail "서명 타임스탬프가 없습니다."
    fi
}
verify_app() {
    local contents="$1/Contents" info="$1/Contents/Info.plist" resource details
    verify_signature "$1"
    details=$(codesign -dvv "$1" 2>&1)
    grep -F '(runtime)' <<<"$details" >/dev/null || fail "Hardened Runtime 누락"
    grep -Fx "Identifier=$bundle" <<<"$details" >/dev/null || fail "서명 식별자 불일치"
    [[ $(plutil -extract CFBundleShortVersionString raw "$info") == "$version" ]]
    [[ $(plutil -extract CFBundleVersion raw "$info") == "$build_number" ]]
    [[ $(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$info") == "$scheme" ]]
    [[ $(plutil -extract LSMinimumSystemVersion raw "$info") == 14.0 ]]
    grep -F "$scheme://play" "$contents/Resources/NotchPlay-Setup.html" >/dev/null || fail "브라우저 연결 주소 불일치"
    [[ $(lipo -archs "$contents/MacOS/NotchPlay") == arm64 ]]
    for resource in LICENSE NOTICE NotchPlay.icns NotchPlay-Setup.html Sunset.mp4; do
        [[ -s "$contents/Resources/$resource" ]] || fail "리소스 누락 $resource"
    done
}
verify_app "$app"
mkdir "$stage" "$mount"
ditto --norsrc "$app" "$stage/NotchPlay.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "$volume" -srcfolder "$stage" "$dmg"
codesign --force --identifier "$bundle.dmg" "${signing[@]}" "$dmg"
verify_signature "$dmg"

if [[ "$mode" == --notarize ]]; then
    receipt="$work/notary.json"
    status=0
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json >"$receipt" || status=$?
    submission=$(plutil -extract id raw "$receipt") || fail "제출 결과를 확인하세요. $receipt"
    echo "Apple 제출 ID $submission"
    if [[ "$status" != 0 || $(plutil -extract status raw "$receipt") != Accepted ]]; then
        xcrun notarytool log "$submission" --keychain-profile "$NOTARY_PROFILE" "$work/notary-log.json" || true
        fail "공증 승인 실패. 작업 폴더의 공증 결과를 확인하세요."
    fi
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    verify_signature "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg"
fi
hdiutil verify -quiet "$dmg"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
mounted=yes
[[ $(readlink "$mount/Applications") == /Applications ]] || fail "Applications 링크 오류"
verify_app "$mount/NotchPlay.app"
if [[ "$mode" == --notarize ]]; then
    spctl --assess --type execute --verbose=4 "$mount/NotchPlay.app"
fi
hdiutil detach "$mount" >/dev/null
mounted=no
(cd "$work" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
mkdir -p "$out"
mv "$dmg" "$dmg.sha256" "$out/"
(cd "$out" && shasum -a 256 -c "$name.dmg.sha256")
echo "$out/$name.dmg"
