#!/bin/bash
# Puts what the release workflow signs and notarizes with into the repository's `release` environment.
# Checks everything first and prints no secret. Run it again after renewing the certificate or the key.
#
# Usage: scripts/setup-signing.sh <private-key.pem> <developer-id.cer> <AuthKey_ID.p8>
#   private-key.pem   key of the "Developer ID Application" certificate
#   developer-id.cer  that certificate, as downloaded from developer.apple.com
#   AuthKey_ID.p8     individual App Store Connect API key; its ID is read from the file name
set -euo pipefail
[[ $# -eq 3 ]] || { sed -n '5,8s/^# //p' "$0" >&2; exit 1; }
KEY="$1" CERTIFICATE="$2" NOTARY="$3"
REPO=anilmetin0/winmouse
TEAM=4FHPU4QAXA
KEY_ID="$(basename "$NOTARY" .p8)"; KEY_ID="${KEY_ID#*_}"
# macOS's own LibreSSL writes a PKCS#12 that `security import` reads.
OPENSSL=/usr/bin/openssl

umask 077
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
"$OPENSSL" x509 -inform der -in "$CERTIFICATE" -out "$TMP/cert.pem"
[[ "$("$OPENSSL" x509 -in "$TMP/cert.pem" -noout -subject -nameopt RFC2253)" == *"OU=$TEAM,"* ]] \
    || { echo "The certificate does not belong to team $TEAM" >&2; exit 1; }
# The runner may lack Apple's intermediate certificate, and codesign needs the whole chain.
curl -fsSL https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer | "$OPENSSL" x509 -inform der -out "$TMP/g2.pem"
security verify-cert -q -c "$TMP/cert.pem" -c "$TMP/g2.pem" -p codeSign
"$OPENSSL" rand -hex 24 | tr -d '\n' > "$TMP/password"
"$OPENSSL" pkcs12 -export -name "WinMouse Developer ID" -inkey "$KEY" -in "$TMP/cert.pem" -certfile "$TMP/g2.pem" \
    -passout "file:$TMP/password" -out "$TMP/developer-id.p12"
xcrun notarytool history --key "$NOTARY" --key-id "$KEY_ID" > /dev/null
echo "The certificate, its chain and the notary key are good."

# An environment instead of repository secrets, so that only a v* tag gets the keys, never another branch.
ENVIRONMENT="repos/$REPO/environments/release"
if [[ "$(gh api "$ENVIRONMENT/deployment-branch-policies" --jq '.branch_policies[].name' 2>/dev/null)" != 'v*' ]]; then
    gh api -X PUT "$ENVIRONMENT" --silent --input - \
        <<< '{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}'
    gh api -X POST "$ENVIRONMENT/deployment-branch-policies" --silent -f name='v*' -f type=tag
fi
secret() { gh secret set "$1" --repo "$REPO" --env release; }
base64 < "$TMP/developer-id.p12" | secret DEVELOPER_ID_P12_BASE64
secret DEVELOPER_ID_PASSWORD < "$TMP/password"
base64 < "$NOTARY" | secret NOTARY_KEY_BASE64
printf '%s' "$KEY_ID" | secret NOTARY_KEY_ID
echo "4 secrets set for $REPO. The next v* tag is signed and notarized."
