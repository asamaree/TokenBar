# <img src="docs/icon.png" width="38" alt=""> TokenBar

See your remaining Codex allowance and reset countdown in the Mac menu bar. Get a warning when you might run out before the next reset.

**Free public beta** · Apple Silicon · macOS 26 or later · Local Codex sessions

[Download 1.5 for Mac](https://github.com/asamaree/TokenBar/releases/download/v1.5/TokenBar-1.5.dmg) · [Install and verify](#install-and-update) · [Build from source](#build-from-source) · [Privacy](#local-data-and-troubleshooting) · [Feedback](https://github.com/asamaree/TokenBar/issues)

> **Before you open the app**
>
> This beta is ad hoc signed. Apple hasn’t notarized it, so macOS may block the first launch. Verify the download and review [Apple’s guidance](https://support.apple.com/en-us/102445). Stop if you don’t trust the file or macOS reports damage or malware.

[Visit the website](https://asamaree.github.io/TokenBar/) · [Illustrated setup guide](https://asamaree.github.io/TokenBar/install.html) · [Privacy details](https://asamaree.github.io/TokenBar/privacy.html) · [Release notes](https://github.com/asamaree/TokenBar/releases/tag/v1.5)

TokenBar uses the limits reported in local Codex session files. A ChatGPT web session alone won’t provide readings. All screenshots below use sample data.

## At a glance

<table>
<tr>
<td width="38%" valign="top"><img src="docs/panel.png" width="308" alt="TokenBar showing five-hour and weekly balances, safe pace, confidence and a 24-hour chart"></td>
<td valign="top">

**Read your limits**<br>
The gauge tracks your remaining allowance and turns red below 15%. A weekly-only account gets a weekly chart automatically. Hover over the chart to see the balance at a particular time.

**Plan your next session**<br>
Safe pace divides remaining percentage points by hours until reset. With 40% left and eight hours to go, that’s 5% per hour. In the final hour the estimate is capped at the remaining balance.

**Know when to slow down**<br>
The tick on each bar marks the fraction of time left in the cycle. Forecast confidence reflects the amount and consistency of recent data. It’s an estimate. A stale reading means TokenBar needs a new observation from Codex.

**Choose your alerts**<br>
Set warning levels, a cooldown and quiet hours. Unusual usage alerts need a drop of at least ten percentage points in the past hour and at least twice the median drop across five or more prior active hours.

</td>
</tr>
</table>

## Understand your usage

Select **Usage Analytics** to compare periods, inspect a day or hour by hovering over a bar, and see which models you use most. The history picker changes the analytics view and CSV export while the menu bar continues to follow the latest reported limit. Token counts include cached input and can differ from allowance usage.

![Usage Analytics showing the account picker, daily budget, estimated active time, seven days of token counts and an hourly activity grid](docs/analytics.png)

## Make it yours

Search Settings for an option or use the back and forward buttons to revisit a page. Changes save automatically. In **Appearance**, choose System, Light or Dark, preview the menu bar with your current balance, switch icons and set compact mode for a crowded menu bar. When two limits are available, scroll over the gauge to change modes. Smart mode prioritizes the earliest predicted shortage.

![Dark appearance settings with a menu bar preview, compact mode and four icon choices](docs/settings.png)

With the usage panel focused, press **⌘R** to refresh, **⌘1** for Analytics, **⌘,** for Settings or **Esc** to close. Shortcuts can open `tokenbar://usage`, `tokenbar://analytics` and `tokenbar://settings`.

## Install and update

1. Download **TokenBar-1.5.dmg** from [GitHub Releases](https://github.com/asamaree/TokenBar/releases/tag/v1.5). Verify it using the [local file checker](https://asamaree.github.io/TokenBar/install.html#verify) or the Terminal instructions below.
2. Quit older copies. Open the DMG, drag TokenBar into Applications, eject the disk image and launch TokenBar from Applications.
3. If macOS cannot verify the developer, read [Apple’s first-launch instructions](https://support.apple.com/en-us/102445). Only proceed if you trust the release. Never disable Gatekeeper.
4. Follow the welcome tour and click the gauge in the menu bar. Send a prompt in Codex on this Mac if you need a first reading.

<details>
<summary>Verify TokenBar 1.5 in Terminal</summary>

With the file in Downloads, run

```sh
shasum -a 256 "$HOME/Downloads/TokenBar-1.5.dmg"
```

Compare all 64 characters with the [published checksums](docs/checksums/SHA256SUMS-1.5.txt). The 1.5 DMG should match

```text
5998ed68f032aaceeb77c06562d06c6f8ae705a26722b2d357dd7d3ef26f17fd
```

If it differs, stop. A matching checksum confirms the file matches the release. It cannot establish the safety or identity of the publisher.

</details>

From version 1.4 onward, right-click the gauge and select **Check for Updates…**. Sparkle verifies signed update archives. Automatic checks run daily by default. Change checks and optional installation in **Settings → About**. Earlier versions require a manual upgrade.

## Local data and troubleshooting

- **Source** — TokenBar watches the sessions folder under `CODEX_HOME` or `~/.codex`. It also checks periodically and after wake. Refresh rereads local data without contacting Codex.
- **History** — A local SQLite cache stores numerical usage records, model names, file positions and hashed identifiers. Analytics uses up to 61 days for comparisons and 30 days of limit readings. The cache excludes prompt text, login tokens and raw account identifiers.
- **Accounts** — TokenBar groups histories by session creator metadata when available. It keeps unidentified sessions and changes of plan or limits inside a resumed session separate. Switching accounts inside one session without changing its metadata or limits can go undetected.
- **Missing data** — In **Settings → Diagnostics**, check the last reading, skipped records and file monitoring status. Try **Check Now** or **Rebuild Cache**. Rebuilding leaves the original Codex logs intact.
- **Feedback** — Draft a report in **Settings → Feedback**. **Review on GitHub** sends the title, details and app version to GitHub in a browser URL before you submit. Issues are public once posted. Keep private information out of the draft. No session logs are attached.
- **Network** — Update checks send normal network metadata to GitHub. Usage calculations stay on your Mac.
- **Uninstall** — **Settings → About → Uninstall TokenBar** moves the app to Trash and clears preferences, login registration, notifications, Spotlight entries and the app cache. Codex sessions, CSV exports and downloaded installers remain.

## Build from source

Install Apple’s Command Line Tools with the macOS 26 SDK or newer. Review the [v1.5 source](https://github.com/asamaree/TokenBar/tree/v1.5), quit other copies and build the tagged release in a new directory.

```sh
git clone --depth 1 --branch v1.5 https://github.com/asamaree/TokenBar.git
cd TokenBar
bash build.sh
bash Tests/run.sh
open .build/TokenBar.app
```

The build verifies a pinned Sparkle 2.11.0 archive and includes its license. Tests use synthetic sessions in a separate test bundle. On a Mac with a desktop session, run the file-event check or regenerate these sample screenshots with

```sh
.build/Checks.app/Contents/MacOS/TokenBar --test-watch
.build/Checks.app/Contents/MacOS/TokenBar --test-settings
.build/Checks.app/Contents/MacOS/TokenBar --screenshots
```

The app checks for official GitHub releases by default. To keep building locally, turn off automatic checks in Settings → About. Maintainers can review the [release instructions](packaging/README.md).

## Usage and source

TokenBar is free to use. Its source is public for inspection and local builds. The author reserves reuse and redistribution rights. See the [usage and source notice](RIGHTS.md). Sparkle retains its own license.

TokenBar is independent software and is not affiliated with OpenAI.
