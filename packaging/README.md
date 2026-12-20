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

## Publish a release

1. Create a draft release tagged `v<version>` on the tested commit. Attach the DMG, signed `appcast.xml` and `SHA256SUMS-<version>.txt` from `.build`. Check the uploaded sizes and SHA-256 values before making the release public and marking it latest. Never replace an existing live archive.
2. Download the public assets into an empty folder and run `shasum -a 256 -c SHA256SUMS-<version>.txt` there. Compare against the local manifest too. Verify that the latest feed resolves to the same signed file. Test a new installation and an upgrade from an older build.
3. Keep the matching manifest in `docs/checksums/`. Update the version, links, sizes and digest in the README and website, including the file size check in `docs/verify.js`. Keep previous manifests so older downloads can be checked.

## Free beta website

The site in `docs/` is static. Preview `docs/index.html` locally. Test the download link and verify a release DMG on the installation page. Use only sample data in screenshots. Keep the warning about first launch visible for ad hoc builds.

To publish when approved, use [GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site) with **Deploy from a branch**, `main` and `/docs`. Keep `.nojekyll` in the folder. Confirm HTTPS, the share image URL, privacy page and installation guide under `https://asamaree.github.io/TokenBar/`. No custom domain or third-party analytics service is needed.
