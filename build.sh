#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
archive=.build/sparkle.tar.xz
if [[ ! -f "$archive" ]]; then
    curl -fLSs https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive"
fi
echo "34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  $archive" | shasum -a 256 -c -
mkdir -p .build/sparkle
tar -xf "$archive" -C .build/sparkle
dir=.build/TokenBar.app/Contents
mkdir -p "$dir/MacOS"
cat > "$dir/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>DTPlatformName</key><string>macosx</string>
<key>CFBundleExecutable</key><string>TokenBar</string>
<key>CFBundleIdentifier</key><string>local.ali.TokenBar</string>
<key>CFBundleIconFile</key><string>TokenBar.icns</string>
<key>CFBundleName</key><string>TokenBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>13</string>
<key>CFBundleShortVersionString</key><string>1.5</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>TokenBar</string><key>CFBundleURLSchemes</key><array><string>tokenbar</string></array></dict></array>
<key>SUFeedURL</key><string>https://github.com/asamaree/TokenBar/releases/latest/download/appcast.xml</string>
<key>SUPublicEDKey</key><string>5Viwc0fUTDPeCGzkX6SHRffDSLN8uPQG9MEwg0HcxO4=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAutomaticallyUpdate</key><false/>
<key>SUScheduledCheckInterval</key><integer>86400</integer>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
mkdir -p "$dir/Resources" "$dir/Frameworks"
ditto .build/sparkle/Sparkle.framework "$dir/Frameworks/Sparkle.framework"
cp .build/sparkle/LICENSE "$dir/Resources/Sparkle-License.txt"
swiftc -module-cache-path .build/cache Icon.swift MakeIcon.swift -o .build/make-icon
.build/make-icon
swiftc -target arm64-apple-macosx26.0 -module-cache-path .build/cache -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Icon.swift Smart.swift Panel.swift Setup.swift Insights.swift Integration.swift Distribution.swift SessionIndex.swift TokenBar.swift -o "$dir/MacOS/TokenBar"
if [[ -n "${IDENTITY:-}" ]]; then
    framework="$dir/Frameworks/Sparkle.framework"
    for component in Versions/B/XPCServices/*.xpc Versions/B/Autoupdate Versions/B/Updater.app; do
        for item in "$framework"/$component; do codesign --force --options runtime --timestamp --sign "$IDENTITY" "$item"; done
    done
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$framework"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" .build/TokenBar.app
else
    codesign --force --sign - .build/TokenBar.app
fi
codesign --verify --deep --strict .build/TokenBar.app
