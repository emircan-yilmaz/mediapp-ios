# MediApp iOS

iOS app for MediApp, a medication reminder and dose tracker for people who take several medications and keep asking themselves "did I already take that one?". The backend and the Android app live in their own repositories, `mediapp-api` and `mediapp-android`.

Built with Swift and SwiftUI. The phone keeps its data in SQLite through GRDB.

## Where it stands

The Android app is further along, and this one follows it in the same order:

- The four tabs: Today, Calendar, Medications and Profile
- The theme: warm beige with a dusty rose accent, in light and dark, with a setting to follow the phone or pick one
- Figtree for the text, growing with the phone's text size setting
- The schedule engine: the dose times each kind of schedule plans, and where a medication taken when needed stands (last dose, the earliest next one, doses in the last 24 hours)
- The phone's tables for medications and their schedules, with the same fields as the backend's
- The Medications tab: the list, and a form to add a medication or change it, with every kind of schedule
- Archiving and deleting a medication, with an undo bar after archiving from the list
- Schedule versions: changing the time or dose ends the current schedule the day before the chosen day and starts a new one on it, so past days keep the plan they had
- The phone's table for dose events (taken, skipped), with the same fields as the backend's
- The Today tab: today's planned doses with their state, and a card on top to answer the latest unmarked dose, or one picked from the list, with Taken or Skip; below them the as-needed medications and the next dose of each medication not due today
- The calendar: a month view with a mark for each day, the chosen day's planned and off-plan doses, and as-needed medications with their next allowed time and a Taken button
- Reminders with AlarmKit, so they ring through silent mode and Focus: an alarm for each of the next 30 moments with a dose or an appointment due, titled with the medication's or the appointment's name, a Live Activity with Stop and Taken buttons on the lock screen and in the Dynamic Island, and a full-screen page in the app for an alarm that rings while it is open
- Answering an alarm with Taken, on the alarm itself too: it records the doses as taken and stops the alarm without opening the app
- Appointments: single or as a series, on the calendar and in a list of their own, with today's, or else the next one, on the Today tab. Each can have an alarm, a notification or both, set to come a chosen time before it; an appointment and a dose due at the same minute share one alarm
- An optional account on the Profile tab, with email and password. Signed in, the phone's records sync with the backend, as in the Android app; the sign-in is kept in the Keychain, on this device only


The app is meant to work fully without an account. Reminders are set on the phone so they fire without a connection; the backend is there for backup, syncing between devices and, later on, sharing with family.

## Building

You need Xcode 27.2 or newer. Open `MediApp.xcodeproj` and run the `MediApp` scheme on a simulator, or from the command line:

```sh
xcodebuild build -project MediApp.xcodeproj -scheme MediApp -destination 'platform=iOS Simulator,name=iPhone 17'
```

The tests use Swift Testing. Run them with Cmd+U in Xcode, or with `xcodebuild test` and the same arguments.

The app runs on iPhone with iOS 26 and newer. Sign-in and sync talk to the API at `http://localhost:5080`, which the simulator reaches on the Mac.

## The fixtures folder

`fixtures/` is a copy of the folder in the backend repository, which has the original. Each JSON file is a small case: a schedule, a date range and the dose times it should produce, or a medication taken when needed and its state at a given moment. The backend, Android and iOS engines all run every file in their tests, so they can't drift apart and ring at different times. When a file is added or changed there, copy it here as well.

## Layout

| Path | What's in it |
| --- | --- |
| `MediApp/` | The app, by feature (`Today`, `Calendar`, `Medications`, `Appointments`, `Profile`, `Sync`) |
| `MediApp/Data/` | The database: tables, migrations and ids |
| `MediApp/Doses/` | Dose events, and the planned doses of a day with their state |
| `MediApp/Scheduling/` | The schedule engine: rules, planned dose times, medications taken when needed |
| `MediApp/Reminders/` | The alarms and appointment notifications: which to set, and keeping them in step with the doses and appointments |
| `MediApp/UI/` | The appearance setting, the type scale and shared views such as the dose card |
| `MediApp/Assets.xcassets/` | Colors, each with a light and a dark value, and icons |
| `MediApp/Fonts/` | Figtree |
| `MediAppWidgets/` | The widget extension: a ringing alarm's Live Activity on the lock screen and in the Dynamic Island |
| `MediAppTests/` | Tests; the engine runs against every file in `fixtures/`, the database in memory |
| `fixtures/` | Shared test cases for the schedule engines |
| `licenses/` | Licenses for the bundled font and icons |

## Licenses

The Figtree font is under the SIL Open Font License 1.1 and the Phosphor icons under the MIT License. Their texts are in `licenses/`. The bundled Health Icons are in the public domain under CC0 1.0 Universal; their source and license link are in `licenses/healthicons-CC0.txt`.
