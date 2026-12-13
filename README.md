# DailyPlan for Mac

A small, local-first daily planner and focus timer for macOS, with a desktop widget.
Plan today's tasks, start a timer with one click (or `⌃⌥Space` from anywhere), and see how much time you actually spent.

SwiftUI + WidgetKit + App Intents. No server, no account, no network access, no analytics. Your data stays in plain JSON files on your Mac.

> **Status:** a personal project, used daily by its author. The UI is currently in Chinese (Japanese is planned); the code and docs are in English.
> It was built with AI assistance (Claude Code), with the author directing the design and reviewing the results.

## Features

- **Today view** – task list with a focus hero card, progress dots and a quick-add bar (`English 30`, `16:30 Drawing 15`, `tomorrow …`).
- **Focus timer** – count-up timer per task; going over the planned time is shown quietly, never as a warning. Auto-pauses when the Mac sleeps.
- **Minimum amount** – each task can have a "tired day" minimum; days that reach it still count.
- **Focus page** – daily totals, streaks, planned-vs-actual chart, per-project breakdown.
- **Notes** – one short note per task per day.
- **Daily routines** – repeat tasks for a number of days (all days or weekdays), or copy yesterday's plan.
- **Menu bar** and **global hotkey** (`⌃⌥Space`) to start/pause.
- **Desktop widget** (small / medium / large): overall progress ring, per-task start/pause buttons, running clock.
- **Safe storage** – atomic writes, daily automatic backups (last 14 kept), files that fail to parse are never overwritten.
- Light / dark appearance.

> Dates (and the midnight rollover) currently use Japan time (`Asia/Tokyo`); other time zones are not supported yet.

## Requirements

- macOS 14 or later
- Xcode (command line tools are enough for the logic tests)
- Python 3 (used by `generate_project.py` to generate the Xcode project)

## Build and install (no developer account needed)

```bash
python3 generate_project.py
xcodebuild -project DailyPlan.xcodeproj -scheme DailyPlan -configuration Release \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
APP=build/Build/Products/Release/DailyPlan.app
codesign -f -s - --entitlements Widget/Widget.entitlements $APP/Contents/PlugIns/DailyPlanWidget.appex
codesign -f -s - --entitlements App/App.entitlements $APP
cp -R $APP ~/Applications/ && open ~/Applications/DailyPlan.app
```

Then right-click the desktop → *Edit Widgets…* → search "DailyPlan" → add the "今日任务" (*Today's Tasks*) widget.

New source files must be added to the list inside `generate_project.py`.

## Try it with the sample plan

In the app, open the *导入／导出* (*Import / Export*) tab and import `Tests/Fixtures/sample-plan.json`.
It is placeholder data used by the tests; it is not a real plan. You can also just type tasks into the quick-add bar.

## Where the data lives

The app and the widget are separate sandboxed processes. They share files in `~/Library/Application Support/DailyPlan/` through a sandbox *temporary exception* entitlement:

| File | Content |
|---|---|
| `plan.json` | current plan (imported + edited in the app) |
| `plan.base.json` / `plan.previous.json` | last imported file / previous version (for conflict detection and restore) |
| `completions.json` | completion records, kept separate so importing a plan never overwrites them |
| `focus.json` | timer sessions |
| `notes.json` | per-task daily notes |
| `Backups/YYYY-MM-DD/` | automatic daily backups |

**Limitation:** the temporary-exception entitlement (used instead of an App Group, which needs a paid developer account) is not accepted by the App Store. This build is meant for local use only.

## Tests

```bash
bash Tests/run.sh
```

Pure-logic tests (dates, import preview/merge, focus statistics, quick-add parsing, backups, notes, corrupt-file handling) compile with `swiftc` and run in a few seconds. UI and widget appearance are checked by hand.

## Layout

- `Shared/` – models, storage, import/validation, focus statistics, quick-add parser (used by app, widget and tests)
- `App/` – main app (SwiftUI)
- `Widget/` – WidgetKit extension and App Intents
- `Tools/make_icon.swift` – draws the app icon
- `Tests/` – logic tests and a sample-plan fixture

## License

MIT – see [LICENSE](LICENSE).
