# TokenBar

See how much Codex allowance you have left and when it resets, right in the macOS menu bar. TokenBar reads local Codex sessions on Apple Silicon Macs running macOS 26 or later.

[Download the latest release](https://github.com/asamaree/TokenBar/releases/latest) · [Report a bug or suggest a feature](https://github.com/asamaree/TokenBar/issues) · [Build from source](#build-from-source)

**[TokenBar 1.5](https://github.com/asamaree/TokenBar/releases/tag/v1.5)** adds usage forecasts, separate account histories and searchable Settings that save changes automatically. The screenshots below use sample data.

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

1. Download the DMG from [Releases](https://github.com/asamaree/TokenBar/releases/latest). Quit older copies before replacing them.
2. Drag TokenBar into Applications and open it. Public test builds are ad hoc signed and lack Apple notarization. Gatekeeper may block them.
3. Send a Codex prompt if no reading appears. Click the gauge to see the latest local limits.

From version 1.4 onward, right-click the gauge and select **Check for Updates…**. Sparkle verifies signed update archives. Automatic checks run daily by default. Change checks and optional installation in **Settings → About**. Earlier versions require a manual upgrade.

## Local data and troubleshooting

- **Source** — TokenBar watches the sessions folder under `CODEX_HOME` or `~/.codex`. It also checks periodically and after wake. Refresh rereads local data without contacting Codex.
- **History** — A local SQLite cache stores numerical usage records, model names, file positions and hashed identifiers. Analytics uses up to 61 days for comparisons and 30 days of limit readings. The cache excludes prompt text, login tokens and raw account identifiers.
- **Accounts** — TokenBar groups histories by session creator metadata when available. It keeps unidentified sessions and changes of plan or limits inside a resumed session separate. Switching accounts inside one session without changing its metadata or limits can go undetected.
- **Missing data** — In **Settings → Diagnostics**, check the last reading, skipped records and file monitoring status. Try **Check Now** or **Rebuild Cache**. Rebuilding leaves the original Codex logs intact.
- **Feedback** — Draft a report in **Settings → Feedback**. **Review on GitHub** opens the title, details and app version in your browser. You decide whether to submit the public issue. Keep private information out of the draft. No session logs are attached.
- **Network** — Update checks send normal network metadata to GitHub. Usage calculations stay on your Mac.
- **Uninstall** — **Settings → About → Uninstall TokenBar** moves the app to Trash and clears preferences, login registration, notifications, Spotlight entries and the app cache. Codex sessions, CSV exports and downloaded installers remain.

## Build from source

Use Apple command-line tools with the macOS 26 SDK or newer. From the repository root, run

```sh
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

Forks must replace the bundle identifiers, project links, update feed and public signing key before distribution. See the [release instructions](packaging/README.md).

TokenBar is independent software and is not affiliated with OpenAI.
