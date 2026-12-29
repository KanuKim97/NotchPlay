# Shared by build.sh and Tools/check-update.sh. The pin file contains only the public certificate fingerprint.
pin="$HOME/Library/Application Support/NotchPlay/signing.sha1"
if [[ ! -r "$pin" ]]; then
    echo "서명 지문이 없습니다. 최초 설정은 ./Tools/setup-signing.sh 를 실행하세요." >&2
    exit 1
fi
identity=$(cat "$pin")
if [[ ! "$identity" =~ ^[0-9A-F]{40}$ ]]; then
    echo "NotchPlay 서명 지문 형식 오류" >&2
    exit 1
fi
app_id="local.notchplay.desktop"
requirement="identifier \"$app_id\" and certificate leaf = H\"$(echo "$identity" | tr A-F a-f)\""

designated_requirement() {
    /usr/bin/codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'
}

verify_notchplay() {
    /usr/bin/codesign --verify --strict -R="${requirement}" "$1" || return 1
    if [[ "$(designated_requirement "$1")" != "$requirement" ]]; then
        echo "서명 식별 기준 불일치. 업데이트를 중단합니다." >&2
        return 1
    fi
}
