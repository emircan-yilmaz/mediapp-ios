# MediApp iOS

iOS app for MediApp, a medication reminder and dose tracker for people who take several medications and keep asking themselves "did I already take that one?". The backend and the Android app live in their own repositories, `mediapp-api` and `mediapp-android`.

Built with Swift and SwiftUI. The phone keeps its data in SQLite through GRDB.

## Where it stands

Just started. The Android app is further along, and this one follows it in the same order:

- The four tabs: Today, Calendar, Medications and Profile
- The theme: warm beige with a dusty rose accent, in light and dark, with a setting to follow the phone or pick one
- Figtree for the text, growing with the phone's text size setting
- The schedule engine: the dose times each kind of schedule plans, and where a medication taken when needed stands (last dose, the earliest next one, doses in the last 24 hours)
- The phone's tables for medications and their schedules, with the same fields as the backend's
- The Medications tab: the list, and a form to add a medication or change it, with every kind of schedule

Archiving and deleting a medication come next, then keeping past days on their old plan when a schedule changes, then the Today and Calendar tabs, and reminders.

The app is meant to work fully without an account. Reminders are set on the phone so they fire without a connection; the backend is there for backup, syncing between devices and, later on, sharing with family.

## Building

You need Xcode 27.2 or newer. Open `MediApp.xcodeproj` and run the `MediApp` scheme on a simulator, or from the command line:

```sh
xcodebuild build -project MediApp.xcodeproj -scheme MediApp -destination 'platform=iOS Simulator,name=iPhone 17'
```

The tests use Swift Testing. Run them with Cmd+U in Xcode, or with `xcodebuild test` and the same arguments.

The app runs on iPhone with iOS 26 and newer.

## The fixtures folder

`fixtures/` is a copy of the folder in the backend repository, which has the original. Each JSON file is a small case: a schedule, a date range and the dose times it should produce, or a medication taken when needed and its state at a given moment. The backend, Android and iOS engines all run every file in their tests, so they can't drift apart and ring at different times. When a file is added or changed there, copy it here as well.

## Layout

| Path | What's in it |
| --- | --- |
| `MediApp/` | The app, by feature (`Medications`, `Profile`, ...) |
| `MediApp/Data/` | The database: tables, migrations and ids |
| `MediApp/Scheduling/` | The schedule engine: rules, planned dose times, medications taken when needed |
| `MediApp/UI/` | The appearance setting and the type scale |
| `MediApp/Assets.xcassets/` | Colors, each with a light and a dark value, and icons |
| `MediApp/Fonts/` | Figtree |
| `MediAppTests/` | Tests; the engine runs against every file in `fixtures/`, the database in memory |
| `fixtures/` | Shared test cases for the schedule engines |
| `licenses/` | Licenses for the bundled font and icons |

## Licenses

The Figtree font is under the SIL Open Font License 1.1 and the Phosphor icons under the MIT License. Their texts are in `licenses/`. The bundled Health Icons are in the public domain under CC0 1.0 Universal; their source and license link are in `licenses/healthicons-CC0.txt`.
