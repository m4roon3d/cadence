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

# The web app

The files in the root of this repository are the web version.

### Put it online

Every push to `main` runs the tests and deploys to GitHub Pages: https://m4roon3d.github.io/cadence/

On a phone, open that address in Chrome or Safari and choose "Add to Home screen" in the browser menu.

There is no build step. After any change run `npm run release`, which stamps `sw.js` so installed copies offer the update. The deploy stops if you forget.

### Work on it

    npm start      # http://localhost:8080
    npm test       # cleanup, to-dos, dates and import rules

| File | What it does |
| --- | --- |
| `js/cleanup.js` | Fillers, corrections, punctuation, lists, code words, dictionary. No AI |
| `js/roman.js` | Hindi and Kannada script to Roman letters |
| `js/speech.js` | Microphone, live words, on-device speech, silence detection |
| `js/whisper-worker.js` | Whisper, away from the page |
| `js/ai.js` | Every request to Gemini |
| `js/todos.js` | Finds to-dos and dates, calendar links, meeting highlights |
| `js/store.js` | Saved data, backups, recordings, import from the first version |
| `js/app.js`, `js/ui.js`, `styles.css` | The interface |
| `vendor/` | Whisper's runtime: transformers.js 4.3.2 and ONNX Runtime Web, unchanged apart from bundling |

### Where audio goes

| Choice | Who hears it |
| --- | --- |
| Live words | The browser's speech service, usually Google or Apple. Desktop Chrome uses an on-device language pack instead if one is installed |
| On this phone / computer | Nobody. The model downloads once from Hugging Face |
| Gemini | Google, under your own key |

### Known limits

- A web app can't type into other apps. Cadence copies the result, and on Android accepts messages shared to it. Typing directly into any app needs a native Android app.
- On phones, live words and a saved recording can't happen together, so there is no playback for those.
- Phones stop the microphone when the screen locks or you switch apps. Cadence keeps the screen on while recording.
