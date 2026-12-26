#!/usr/bin/env bash
# Usage: bash release/sign.sh 2.4.0 /secure/path/key.pem   (from dist/)
set -euo pipefail
[[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
zip="KongPass-$1.zip"
umask 077
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
size=$(wc -c < "$zip" | tr -d ' ')
digest=$(shasum -a 256 "$zip" | cut -d' ' -f1)
printf 'KongPass/v1\nv%s\n%s\n%s\nsha256:%s\n' "$1" "$zip" "$size" "$digest" > "$temp/message"
openssl pkeyutl -sign -inkey "$2" -rawin -in "$temp/message" -out "$temp/signature"
test "$(wc -c < "$temp/signature")" -eq 64
printf 'KongPass-Ed25519: '
openssl base64 -A -in "$temp/signature"
printf '\n'
