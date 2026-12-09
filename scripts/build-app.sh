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

identity="${VOICEINPUT_SIGN_IDENTITY:-VoiceInput Local Dev}"
if ! security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null; then
    if [[ -n "${VOICEINPUT_SIGN_IDENTITY:-}" ]]; then
        printf '署名用証明書が見つかりません: %s\n' "$identity" >&2
        exit 1
    fi
    identity=-
fi
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
ditto "$app" "$PWD/build/VoiceInput.app"
codesign --verify --strict "$PWD/build/VoiceInput.app"
printf '%s\n' "$PWD/build/VoiceInput.app"
