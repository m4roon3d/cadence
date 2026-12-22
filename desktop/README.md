# Cadence for Windows

Press **Ctrl+Shift+Space** (you can change it), talk, press it again. Cadence writes it up with Gemini in the style for that kind of window (email in Outlook or Gmail, code in your editor, notes in Notion or Docs, messages everywhere else) and pastes it where you were typing. Esc cancels.

It lives in the system tray. Settings: your Gemini key, language, styles, words to get right, start with Windows, and recent dictation.

Shares its logic with the phone app (`../mobile/lib`). The Windows project files are made in CI by `flutter create`; see `.github/workflows/windows.yml`.
