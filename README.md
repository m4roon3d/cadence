# Cadence

Talk, and get clean writing back.

- `mobile/` is the Android app, built with Flutter. A voice keyboard types what you say into any app, in the style you pick, after a preview. A bubble that works beside any keyboard is optional.
- `brand/` holds the Myna logo and the icon files for Android, iPhone and the web.

## Get the Android app

Every push to `main` builds `cadence.apk`: https://github.com/m4roon3d/cadence/releases/tag/android-latest

Open the file on the phone to install it, then turn on the voice keyboard from the app. Only the optional bubble needs accessibility, and Android blocks that for apps from outside the Play Store until you allow it: App info, the three dots, Allow restricted settings.

## How the app is put together

| Part | What it does |
| --- | --- |
| `mobile/lib/cleanup.dart`, `roman.dart` | Tidies speech with no AI |
| `mobile/lib/brain.dart` | From speech to finished text, including Gemini |
| `mobile/lib/store.dart` | One file in the app's private folder, shared by the app and the bubble |
| `mobile/lib/phone.dart` | The calls an iPhone version has to answer in Swift |
| `mobile/android/.../VoiceKeyboard.kt` | The voice keyboard: talk, pick a style, preview, insert, go back |
| `mobile/android/.../Brain.kt` | Runs the Dart code for the keyboard and the bubble |
| `mobile/android/.../BubbleService.kt` | The bubble: finds the text box and writes into it |
| `mobile/android/.../Hearing.kt` | Phone speech, on-device speech and recording |

## Signing

Set the repository secrets `CADENCE_KEYSTORE_B64` and `CADENCE_KEY_PASSWORD` (key alias `cadence`). Without them each build gets a throwaway key, and Android will not install one build over another.
