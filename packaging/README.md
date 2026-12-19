# Release procedure

Increment CFBundleVersion and CFBundleShortVersionString in build.sh and update the release notes in Distribution.swift. Use a clean checkout and keep private keys outside Git.

Install Python 3 and dmgbuild 2.0.0 in a virtual environment. The Sparkle signing key must exist in the release Mac’s Keychain under the account local.ali.TokenBar. The script compares the public key with the app before packaging.

For a Developer ID release, set IDENTITY to the Developer ID Application certificate name and NOTARY_PROFILE to an existing notarytool Keychain profile. Run both scripts with those variables exported.

```sh
bash build.sh
.build/TokenBar.app/Contents/MacOS/TokenBar --test-smart
bash packaging/package.sh
```

With IDENTITY set, packaging submits the signed DMG for notarization and validates the stapled ticket before signing the update archive. Without IDENTITY the result is an ad hoc test build only. Test the mounted application and verify the release on a separate Mac before broad distribution.

Upload the matching DMG and appcast.xml from .build to a GitHub release tagged v followed by the marketing version. Mark it latest only after both files are in place. Verify the public feed and compare the downloaded archive digest against the local digest. Never replace a live release archive in place.
