# Commonplace

An offline-first personal workspace for **Habits, Todo, Calendar and Plans**. Commonplace keeps your data on your device in SQLite. No account, cloud service or built-in AI is required. Android is the supported phone target; desktop support is still experimental.

## Install on Android

[![Download the latest APK](https://img.shields.io/badge/Download_for_Android-Latest_APK-087E9B?logo=android&logoColor=white)](https://github.com/bonk18/Commonplace/releases/latest/download/app-release.apk)

1. Download the APK using the button above, or choose a version on the [Releases page](https://github.com/bonk18/Commonplace/releases).
2. Open the downloaded `app-release.apk` on your Android phone. If prompted, allow **Install unknown apps** for the browser or file manager you used, then confirm the installation.
3. Open **Commonplace** and follow the skippable first-run tour. The app works offline; reminders require additional Android permissions only if you use them.

Future GitHub releases signed with the same key can update this installation without clearing data. A locally built **debug/profile** APK has a different signature and cannot be replaced by the GitHub APK in place. Export a `.notibak` from **Settings → Backup & restore** before changing installations; do not uninstall an app containing data you want to keep.

## Screenshots

These screenshots contain **mock data**, not personal records.

| Home | Habits | Todo |
| :---: | :---: | :---: |
| <img src="demo_photos/home.png" alt="Commonplace home screen" width="220"> | <img src="demo_photos/habits.png" alt="Habits and weekly progress" width="220"> | <img src="demo_photos/todo.png" alt="Todo sections and tasks" width="220"> |

| Calendar | Plans |
| :---: | :---: |
| <img src="demo_photos/calendar.png" alt="Calendar with dated items" width="220"> | <img src="demo_photos/plans.png" alt="Plans dashboard" width="220"> |

## What you can do

- **Habits:** log daily activity, view your week and see progress.
- **Todo:** organize actions into sections and optionally give them dates. Dated todos also appear in Calendar; completed todos expire at the start of the next local month when the app runs. Overdue unfinished todos remain.
- **Calendar:** browse month, week, day and agenda views; create one-time or recurring entries, edit or skip individual occurrences, search and request local reminders. Dated Plan tasks appear read-only without creating Calendar events or reminders. Non-kept one-time entries remain through their event year; kept and recurring entries stay.
- **Plans:** create tracks, phases, tasks, milestones and resources by hand, or import a version-1 JSON plan. The app provides copyable prompts for formatting an existing plan with an *external* AI service; Commonplace itself never sends your data to one. Plans do **not** create todos automatically.
- **Appearance and first-run tour:** see a bundled wallpaper chosen at launch and adjust card/background opacity in Settings; new installations get a skippable tour, and **Settings → Take the tour** replays it.
- **Portable backup:** export or restore a `.notibak` file from **Settings → Backup & restore**. Import replaces supported app data, so export a copy of anything you want to keep first.

Reminders depend on Android notification and exact-alarm permissions. Opening or resuming the app refreshes a bounded local reminder schedule (up to 366 days and 400 pending alarms). All dates use the device's clock and timezone; no internet connection is needed.

## Build from source

Install Flutter with a Dart SDK compatible with [`pubspec.yaml`](pubspec.yaml), plus the Android SDK. Then:

```bash
flutter pub get
flutter run
```

The Android application ID remains `com.example.notification_app` so existing installations keep their data on compatible in-place updates. Do not change it casually. SQLite schema version **10** and `.notibak` format **7** are independent. See [database architecture](docs/DATABASE_ARCHITECTURE.md) and [Plans import contract](docs/PLANS_FEATURE.md).

**Releasing:** see [Android signing and GitHub release instructions](docs/RELEASING.md). Release APKs require a private signing key; do not publish a debug/profile build or an unsigned APK. Keep signing keys and user backups out of this repository.
