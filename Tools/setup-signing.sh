#!/bin/bash
# One-time local setup. Never replace a lost identity silently.
set -euo pipefail
umask 077
name="NotchPlay Local Code Signing"
config="$HOME/Library/Application Support/NotchPlay"
pin="$config/signing.sha1"
keychain=$(/usr/bin/security default-keychain -d user | sed -E 's/^[[:space:]]*"//; s/"$//')
[[ -f "$keychain" ]] || { echo "사용자 키체인을 찾지 못했습니다." >&2; exit 1; }
if [[ -e "$pin" ]]; then
    echo "기존 서명 설정을 유지합니다. $pin"
    exit 0
fi
mkdir -p "$config"
work=$(mktemp -d "${TMPDIR:-/tmp}/NotchPlay-Signing.XXXXXXXX")
trap 'rm -f "$work/key.pem" "$work/cert.pem" "$work/request.cnf" "$work/key.der"; rmdir "$work"' EXIT
if /usr/bin/security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    echo "같은 이름의 인증서가 이미 있습니다. 기존 인증서 지문을 확인해 복구하세요." >&2
    exit 1
fi
cat > "$work/request.cnf" <<CONF
[req]
prompt = no
distinguished_name = subject
x509_extensions = signing
[subject]
CN = $name
[signing]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONF
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 3650 \
    -config "$work/request.cnf" -keyout "$work/key.pem" -out "$work/cert.pem"
fingerprint=$(/usr/bin/openssl x509 -in "$work/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d ':')
[[ "$fingerprint" =~ ^[0-9A-F]{40}$ ]]
/usr/bin/openssl rsa -in "$work/key.pem" -outform DER -out "$work/key.der"
/usr/bin/security import "$work/key.der" -k "$keychain" -t priv -f openssl -x -T /usr/bin/codesign
/usr/bin/security import "$work/cert.pem" -k "$keychain" -t cert
/usr/bin/security find-identity -p codesigning "$keychain" | grep -F "$fingerprint" >/dev/null
printf '%s\n' "$fingerprint" > "$pin"
echo "NotchPlay 서명 인증서를 등록했습니다."
