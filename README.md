# Training Tracker

*English · [Română](README.ro.md)*

An app that keeps track of your training attendance, instead of a manually filled-in spreadsheet. After each training the phone asks whether you went, and the answer is saved in a calendar with statistics.

The idea behind it, whatever the sport: **remind you proactively and keep a calendar log**, so staying organized takes less effort.

The app is in Romanian (it is called **Tracker antrenamente** on the phone). Built with the help of AI (Claude), from the author's requirements.

| | Android | iPhone |
|---|---|---|
| Status | in daily use | test version, **not yet tried on a real iPhone** |
| Download | the release marked **Latest** | the newest `ios-test` release, following the [guide](flutter/IOS.ro.md) (in Romanian) |

## What it does

- **Several sports**, each with its own days, hours, history and statistics. A program change applies from a date you pick, without rewriting the past.
- **It asks you, so you don't have to remember.** After each training you get a notification you can answer directly. Unanswered days stay open, and it asks again at the time set in Settings.
- **Answers:** attended, missed, or not held (cancelled; left out of the statistics).
- **It checks your calendar**, if you want (Google Calendar included): when another event clashes with training, it asks an hour before whether you're still going.
- **Overlapping trainings:** an hour before, it asks which one you're going to, and marks the other one as missed.
- **Events** on any day or range of days, with your own name; **important events** (an exam, a competition) are gold in the calendar.
- **Vacation:** mark the dates once and you won't be asked about them.
- **Archive and resume** a sport. A pause is never counted against you: it is shown apart, and coming back gets you a welcome.
- **Colour-coded calendar** and statistics per month and year, as "attended / scheduled". The percentage uses only answered days.
- **Backups:** manual, or automatic once a week to a file you choose, for example on Google Drive (Android only).

Data stays on the phone. The app has no server, no account and no internet access of its own. See the [privacy policy](PRIVACY.md).

Notifications can arrive late (up to an hour) because of Android's battery saving. A calendar question that would arrive after training has started is not sent.

## Install on Android

1. Download the `.apk` from the release marked **Latest**.
2. Open it on your phone and allow the install from "unknown sources" if asked.
3. Allow notifications on first launch.
4. Recommended: exclude the app from battery optimization.

Requires Android 7.0 or newer. To get updates automatically, add `https://github.com/CristianVita/training-tracker` in [Obtainium](https://github.com/ImranR98/Obtainium).

A new install starts with an empty history, from the day you install it.

## Moving from the old app (v1.4 and earlier)

The new app installs **next to** the old one and does not take over its data by itself.

1. In the old app: **Setări** (Settings) → **Salvează o copie** (Save a copy).
2. Install the new APK.
3. In the new app: **Setări** → **Restaurează dintr-o copie** (Restore from a copy) and pick that file.
4. Check that the calendar and statistics look right.
5. In the new app, set the question time again and turn on the calendar check and automatic backup if you used them.
6. Uninstall the old app, so you aren't asked twice.

If you use Obtainium, add the repo again after step 6, since Android treats this as a different app.

## Code

The app is written in Flutter, in [`flutter/`](flutter/):

```
cd flutter
flutter test
flutter build apk --release
```

The `app/` folder holds the old Kotlin app, no longer developed.
