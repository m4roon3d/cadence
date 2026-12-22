# Cadence

Voice dictation. `mobile/` is the Flutter app (Android now, iPhone later). `desktop/` is Cadence for Windows; it reuses `mobile/lib` by path and is built only in CI (`windows.yml` makes the Windows project with `flutter create`).

- Cleanup must never change meaning. When unsure, leave the words alone, and add a test for every fix.
- Say honestly where audio goes for each way of listening.
- Marigold is only for the microphone and recording. The Myna is the logo.
- The bubble must never appear on password boxes or keep what is on screen.
- Shared logic goes in Dart so the iPhone version can use it.

## Ship
target: android-apk
merge: on-"Merge"
checks: cd mobile && flutter analyze && flutter test

The web app is in the root. Run `npm run release` after changing it, or installed copies will not update. Keep `js/cleanup.js` and `mobile/lib/cleanup.dart` in step.
