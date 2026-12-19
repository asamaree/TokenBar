#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -x .build/TokenBar.app/Contents/MacOS/TokenBar ]]; then bash build.sh; fi
app=.build/Checks.app
ditto .build/TokenBar.app "$app"
plutil -replace CFBundleIdentifier -string local.ali.TokenBar.Checks "$app/Contents/Info.plist"
plutil -remove CFBundleURLTypes "$app/Contents/Info.plist"
swiftc -D DEVELOPMENT -target arm64-apple-macosx26.0 -module-cache-path .build/cache -F .build/sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Icon.swift Smart.swift Panel.swift Setup.swift Insights.swift Integration.swift Distribution.swift SessionIndex.swift TokenBar.swift Tests/Checks.swift -o "$app/Contents/MacOS/TokenBar"
codesign -fs - "$app"
mkdir -p .build/empty/sessions
export CODEX_HOME="$PWD/.build/empty"
"$app/Contents/MacOS/TokenBar" --test-smart
"$app/Contents/MacOS/TokenBar" --test-index
