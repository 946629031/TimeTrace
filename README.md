# TimeTrace

> English · [中文](README_CN.md)

**Ever had one of those days where you were busy from morning to night, yet can't recall where the time went?**

TimeTrace is a time tracker that runs entirely on your own Mac. It quietly records in the background which app you're using and which page you're viewing at any moment, then turns your day into a picture — so you know what you gave your time to, instead of letting it slip into a black hole.

![Board view](docs/images/demo-board-en.png)

- **Your data stays on your disk**: no network calls, no screenshots, no reading page content, no keystroke capture.
- **It starts when you open it**: no "start" button to press, no manual logbook; keep tracking even after you close the window.
- **Free and open source**: no account, no subscription, no cloud.

> Every screenshot on this page uses **demo data** (fictional app names and `example` domains) — no real personal information.

## Sound familiar?

- The day is over and all you can say is "I was busy," but not with what;
- You barely slacked off, yet the time still seems to evaporate;
- You want a real breakdown: how much went to study, work, and entertainment;
- You want to hand a day's data to your AI agent and ask it to reconstruct "what I was doing, hour by hour."

TimeTrace is built for exactly these questions. It doesn't judge you — it just puts the facts in front of you.

## What it can do

### Tracks automatically, no effort from you

Open it and it's on. Foreground app time is recorded automatically, each segment closed the moment you switch apps; timing pauses after 180 seconds of idle, or on lock/sleep, and resumes when you're back. You don't click a thing — the day's record is already there.

![Detail view](docs/images/demo-detail-en.png)

### Records *which page*, not just "the browser was open"

With the optional Chrome extension, "Chrome for two hours" becomes "how long you spent on each page" — URL, title, domain, and duration. The site ranking groups by domain, and every address can be copied or opened in your default browser.

It works fine without the extension, just without page-level detail; other browsers such as Safari and Firefox still get app-level timing.

### Turns your day into a picture

The board view renders the day as a set of charts: total time, categorized share, Chrome time, a category ring, a 24-hour activity column chart, app and site rankings, and a 7-day trend.

- **Four categories**: study / work / entertainment / uncategorized, so you see at a glance where the time went;
- **Right-click to change**: any record's category can be edited, and your manual edits always win over automated tags;
- **Categorization is offline**: tagged by you or by an AI you direct, with no network requests while the app runs.

### Add your own segments, kept separate from automatic tracking

Some things the system can't see — you wrote in a notebook for half an hour, or had an idea on a walk. The self-log page lets you write down "what I was doing from when to when" and draws it on the same 24-hour axis, but stores and counts it separately from automatic tracking so the two never mix. Start and end can be set to the same moment, to log something that happened right now with no duration.

![Self-log view](docs/images/demo-diary-en.png)

### Let AI help you analyze

Click "Export this day" and it produces a JSON file containing both the raw data for that day and a ready-made prompt explaining what the data is and what format the AI should return. Send the whole thing to your agent and it can reconstruct "what you were doing, hour by hour."

Paste the analysis back in to import it — it's validated and previewed first, and only written to the database after you confirm, so your records never end up as two conflicting ledgers.

![Export for AI](docs/images/demo-export-en.png)

### A few nice touches

- The ranking panel in the detail view switches between stacked and tabbed layouts;
- The interface language switches between Chinese and English in one click, takes effect immediately, and more languages are planned;
- Hovering over chart elements gives feedback, and the category ring's slices and legend highlight each other;
- Closing the main window leaves a menu bar icon, so tracking continues;
- Adjacent records of the same app and URL are merged on write, so switching jitter doesn't split one session into several rows;
- Time spent in Finder / on the desktop isn't counted, so tidying files isn't logged as "using an app."

## Your data belongs to you

This deserves its own section, because the biggest worry about a tracker is "are you watching me?"

- The data file is a single SQLite database on your disk, at a fixed path you can inspect or delete at any time;
- No network, no uploads, no screenshots, no reading page content, no capturing keystrokes;
- The Chrome extension asks only for `tabs` / `nativeMessaging` / `storage` — it never touches history, cookies, or web requests;
- The entire UI and all charts are drawn locally, with no third-party SDKs and no analytics;
- The one exception is the JSON you **export yourself** — it contains URLs and page titles, and where you send it is entirely up to you.

![Settings panel](docs/images/demo-settings-en.png)

## Getting started

Requires macOS 14.0+ and Command Line Tools (no Xcode needed).

```bash
git clone https://github.com/946629031/TimeTrace.git && cd TimeTrace-时迹
./build.sh                      # build and install to /Applications
open -a "TimeTrace"             # launch
```

That's it — three steps. To record specific web pages, spend one more minute installing the Chrome extension:

```bash
./install-host.sh               # register the local Chrome extension messaging config
```

Then enable Developer mode at `chrome://extensions`, choose "Load unpacked" and select the `chrome-extension/` directory in the repo, then fully quit and reopen Chrome. See [chrome-extension/README.md](chrome-extension/README.md) for troubleshooting.

If Gatekeeper blocks it: `xattr -dr com.apple.quarantine TimeTrace.app`.

## Screenshot gallery

![Board view](docs/images/demo-board-en.png)

![Detail view](docs/images/demo-detail-en.png)

![Self-log view](docs/images/demo-diary-en.png)

![Export for AI](docs/images/demo-export-en.png)

![Settings panel](docs/images/demo-settings-en.png)

All screenshots above use demo data.

## Known limitations

Stated honestly, so you don't install it only to find it's not for you:

- It's a **macOS app**, deployment target 14.0+;
- Page-level tracking is **Chrome only** — other browsers are tracked at the app level; tab time accumulates only while Chrome is in the foreground and you're not idle;
- Ad-hoc signed and not notarized, so others will need to sign it themselves or allow it with `xattr` after downloading;
- Categories aren't automatic — they need you, or an AI you direct, to tag them offline; untagged time counts as "uncategorized";
- Imported AI analysis is currently **stored but not displayed** on the board or detail view — the UI for it is still in progress;
- There's one setting for now (the detail ranking layout), and the idle threshold is fixed at 180 seconds;
- Self-logs and automatic tracking are two separate ledgers, with no side-by-side reconciliation view and no support for self-logs crossing midnight.

## Contributing

The architecture, state machines, database schema, and design trade-offs are all in the project docs:

- [Development guide](docs/DEVELOPMENT.md): build, test, environment variables, directory layout, data format
- [Design](docs/design.md) · [Decision records](DECISIONS.md) · [Changelog](CHANGELOG.md)
- Self-tests: `./test.sh` (121 cases, no Xcode required)

## License

MIT — see [LICENSE](LICENSE).
