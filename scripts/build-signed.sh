#!/bin/bash
# Builds build/Cove Dock.app signed with the project's own certificate.
# Takes it from the login keychain, or from COVE_CERTIFICATE (a .p12 file in Base64) and COVE_CERTIFICATE_PASSWORD.
set -euo pipefail
cd "$(dirname "$0")/.."
saved() { security find-generic-password -a cove -s "$1" -w 2>/dev/null || true; }
COVE_CERTIFICATE="${COVE_CERTIFICATE:-$(saved "Cove Releases certificate")}"
COVE_CERTIFICATE_PASSWORD="${COVE_CERTIFICATE_PASSWORD:-$(saved "Cove Releases certificate password")}"
[ -n "$COVE_CERTIFICATE" ] && [ -n "$COVE_CERTIFICATE_PASSWORD" ] || { echo "The certificate is neither in the keychain nor given"; exit 1; }
work=$(mktemp -d); trap 'security delete-keychain "$work/sign.keychain-db" 2>/dev/null || true; rm -rf "$work"' EXIT
# A keychain of its own, gone afterwards. The user's keychains stay as they are.
export COVE_KEYCHAIN="$work/sign.keychain-db"
pass=$(uuidgen)
base64 -d <<< "$COVE_CERTIFICATE" > "$work/sign.p12"
security create-keychain -p "$pass" "$COVE_KEYCHAIN"
security unlock-keychain -p "$pass" "$COVE_KEYCHAIN"
security import "$work/sign.p12" -k "$COVE_KEYCHAIN" -P "$COVE_CERTIFICATE_PASSWORD" -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$COVE_KEYCHAIN" > /dev/null
COVE_IDENTITY=$(security find-certificate -Z "$COVE_KEYCHAIN" | awk '/SHA-1/ { print $NF; exit }')
export COVE_IDENTITY
scripts/build-app.sh
codesign --verify --strict "build/Cove Dock.app"
