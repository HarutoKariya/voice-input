#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product VoiceInputApp
bin_dir="$(swift build -c release --show-bin-path)"
mkdir -p build
stage="$(mktemp -d "$PWD/build/.app.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/VoiceInput.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin_dir/VoiceInputApp" "$app/Contents/MacOS/VoiceInput"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"

identity_selector="${VOICEINPUT_SIGN_IDENTITY:-VoiceInput Local Dev}"
# Self-signed local identities can sign successfully without a trusted root.
# Resolve the exact name (or SHA-1 fingerprint) to a unique signing identity.
identities="$(security find-identity -p codesigning)"
identity="$(awk -v wanted="$identity_selector" '
    $2 ~ /^[[:xdigit:]]+$/ && length($2) == 40 {
        split($0, fields, "\"")
        if ((fields[2] == wanted || toupper($2) == toupper(wanted)) && !seen[$2]++) {
            print $2
        }
    }
' <<< "$identities")"
if [[ "$identity" == *$'\n'* ]]; then
    printf '同名の署名用証明書が複数あります。VOICEINPUT_SIGN_IDENTITY に SHA-1 を指定してください。\n' >&2
    exit 1
fi
if [[ -z "$identity" ]]; then
    if [[ -n "${VOICEINPUT_SIGN_IDENTITY:-}" ]]; then
        printf '署名用証明書が見つかりません: %s\n' "$identity_selector" >&2
        exit 1
    fi
    identity=-
fi
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
ditto "$app" "$PWD/build/VoiceInput.app"
codesign --verify --strict "$PWD/build/VoiceInput.app"
printf '%s\n' "$PWD/build/VoiceInput.app"
