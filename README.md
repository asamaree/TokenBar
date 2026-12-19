# TokenBar

TokenBar is an independent menu bar utility for tracking local Codex usage on Apple Silicon Macs running macOS 26 or later.

[Latest release](https://github.com/asamaree/TokenBar/releases/latest) · [Report an issue](https://github.com/asamaree/TokenBar/issues)

## Install

Open the DMG, drag TokenBar to Applications, then launch it from there. Quit older copies before replacing them. Versions before 1.4 require a manual upgrade.

**Version 1.4.1 is a public test build.** It is ad hoc signed and has not been notarized by Apple. Gatekeeper may block it. Building from source is an option if you trust and have reviewed the code.

## Use

Click the gauge for remaining balances, reset countdowns and a 24-hour chart. If Codex reports only a weekly limit, the chart shows Weekly automatically. When both limits are available, use the chart picker to switch trends or scroll over the menu bar item to change its display. Smart mode prioritizes the earliest predicted shortage. Open Usage Analytics for token counts and trends. Forecasts are estimates and can differ from actual limits.

Right-click the gauge for About and Check for Updates. In Settings → About, choose automatic checks and optional automatic installation. Sparkle checks GitHub daily by default and verifies signed update archives. These checks send normal network metadata to GitHub. They do not upload Codex logs.

Settings → About → Uninstall TokenBar moves the installed copy to Trash after confirmation and clears app preferences, login registration, notifications, Spotlight entries and app-specific cache folders. Codex sessions, exports, installers and files created by older experimental integrations are preserved.

## Data

TokenBar reads local session JSONL files from CODEX_HOME or ~/.codex/sessions. A new Codex prompt may be needed after a reset. The remaining balance trend starts fresh when the reported plan or set of limits changes. Accounts with identical plans and limits can still share a trend. Token counts and CSV exports can span multiple accounts in the same session directory. Exported CSVs contain timestamps, model names and token counts. Do not attach private session logs to issues.

## Build

Install recent Apple command-line tools with the macOS 26 SDK or newer. Run from the repository root.

```sh
bash build.sh
.build/TokenBar.app/Contents/MacOS/TokenBar --test-smart
open .build/TokenBar.app
```

The build downloads the pinned Sparkle 2.11.0 archive and checks its SHA-256 digest. The app includes the Sparkle license. Forks must replace the bundle identifiers, feed URL, project links and update public key before distributing a build. See [release instructions](packaging/README.md).

TokenBar is not affiliated with OpenAI.
