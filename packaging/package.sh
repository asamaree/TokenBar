#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
info=.build/TokenBar.app/Contents/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw "$info")
build=$(plutil -extract CFBundleVersion raw "$info")
image=".build/TokenBar-$version.dmg"
tools=.build/sparkle/bin
account=local.ali.TokenBar
test "$("$tools/generate_keys" --account "$account" -p)" = "$(plutil -extract SUPublicEDKey raw "$info")"
codesign --verify --deep --strict .build/TokenBar.app
swift -module-cache-path .build/cache packaging/Installer.swift
python3 packaging/disk.py "$image" "$version"
if [[ -n "${IDENTITY:-}" ]]; then
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool Keychain profile}"
    codesign --verify --strict -R 'anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' .build/TokenBar.app
    codesign --timestamp --sign "$IDENTITY" "$image"
    xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    spctl --assess --type open --context context:primary-signature "$image"
fi
hdiutil verify "$image" >/dev/null
signature=$("$tools/sign_update" --account "$account" -p "$image")
"$tools/sign_update" --account "$account" --verify "$image" "$signature"
cat > .build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
<channel><title>TokenBar</title><item>
<title>TokenBar $version</title>
<sparkle:version>$build</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
<enclosure url="https://github.com/asamaree/TokenBar/releases/download/v$version/TokenBar-$version.dmg" sparkle:edSignature="$signature" length="$(stat -f %z "$image")" type="application/octet-stream"/>
</item></channel></rss>
XML
"$tools/sign_update" --account "$account" .build/appcast.xml
# Hash the final bytes after Sparkle embeds the signature in the feed.
(
    cd .build
    shasum -a 256 "TokenBar-$version.dmg" appcast.xml | tee "SHA256SUMS-$version.txt"
    shasum -a 256 -c "SHA256SUMS-$version.txt"
)
