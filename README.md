# MEMOIR

> *"Your quiet space."*  
> *"A private place for everything you don't say."*

**MEMOIR** is an offline-first, client-side encrypted personal journaling application for **Android** and **Windows**, built with Flutter. Every entry, tag, mood, and photo is encrypted on your device before being saved locally or synchronized to your own Google Drive App Data folder.

---

## Downloads

Pre-built releases are published directly on GitHub Releases:

- **Latest Release Page:** [github.com/thottadijaswanth/Memoir/releases/latest](https://github.com/thottadijaswanth/Memoir/releases/latest)
- **Android APK:** [MEMOIR-Android.apk](https://github.com/thottadijaswanth/Memoir/releases/latest/download/MEMOIR-Android.apk) *(Android 7.0+ / API 24+)*
- **Windows ZIP:** [MEMOIR-Windows.zip](https://github.com/thottadijaswanth/Memoir/releases/latest/download/MEMOIR-Windows.zip) *(Windows 10 / 11 x64)*
- **Privacy Policy:** [thottadijaswanth.github.io/Memoir/privacy-policy.html](https://thottadijaswanth.github.io/Memoir/privacy-policy.html)

---

## Key Features

- **Calm, Distraction-Free Writing:** Rich-text editor (`Lora` serif & `Inter` UI sans bundled offline), borderless serif titles, debounced autosave, Focus Mode, and optional daily reflection prompts.
- **Offline-First Encrypted Database:** Local **SQLite3MultipleCiphers** database encrypted at rest using an HKDF-SHA256 subkey.
- **Zero-Knowledge Envelope Cryptography:** Random 256-bit Master Encryption Key (MEK), **Argon2id** password derivation, **AES-256-GCM** authenticated encryption, and an independent 160-bit Crockford Base32 **Recovery Key**.
- **Optional Biometric Unlock:** Hardware-gated `AndroidKeyStore` + `BiometricPrompt` `CryptoObject` on Android, and Windows Hello on Windows — always paired with password and recovery key access.
- **Private Google Drive Sync:** Each user connects their own Google account via OAuth 2.0 (`drive.appdata` scope). Only AES-256-GCM ciphertext with opaque UUID filenames (`entry_<uuid>.enc`, `att_<uuid>.enc`) is uploaded. Supports offline queueing, conflict detection with side-by-side resolution, and soft-delete sync.
- **Encrypted Image Attachments & Backups:** Photos are compressed and encrypted locally before disk or Drive storage. Export and non-destructively restore authenticated `.memoirbackup` archives.
- **Timeline, Calendar, Search & On This Day:** Chronological journal (with Windows split-view reader), monthly/yearly calendar with multi-entry day support, private local search, and optional "On this day" reflections.
- **Dark Charcoal & Warm Paper Light Themes:** Designed for long-term daily reading and writing comfort.

---

## Screenshots

> *Screenshots from Android and Windows devices can be placed in `docs/screenshots/` and linked below.*

| Home & Writing Space (Dark) | Journal Split View (Windows) |
|---|---|
| *Placeholder: Add `docs/screenshots/writing-dark.png`* | *Placeholder: Add `docs/screenshots/windows-timeline.png`* |

| Monthly Calendar | Lock & Privacy Screen |
|---|---|
| *Placeholder: Add `docs/screenshots/calendar.png`* | *Placeholder: Add `docs/screenshots/lock-screen.png`* |

---

## Privacy & Security Overview

MEMOIR has **no central server, no ads, no analytics, and no third-party AI processing**.

- **Encrypted before leaving your hands:** Entry titles, rich-text bodies, search index, tags, moods, image attachments, and backup archives are encrypted locally with AES-256-GCM.
- **What Google Drive sees:** Only opaque encrypted files in your private hidden `appDataFolder`, their encrypted sizes, modification timestamps, and opaque sync IDs (`memoirType`, `memoirId`, `memoirRev`).
- **Recovery Key:** Generated during initial setup (`XXXX-XXXX-...`). Allows offline password recovery without losing encrypted entries. Losing both your password and recovery key permanently locks the vault.

Read the full [Privacy Policy](https://thottadijaswanth.github.io/Memoir/privacy-policy.html) and [Security Architecture](docs/SECURITY.md).

---

## Installation

### Android
1. Download [`MEMOIR-Android.apk`](https://github.com/thottadijaswanth/Memoir/releases/latest/download/MEMOIR-Android.apk) on your Android device (Android 7.0+).
2. Open the downloaded `.apk` file and allow installation from your browser or file manager if prompted.
3. Launch **MEMOIR**, set your vault password, and save your recovery key somewhere safe offline.

### Windows
1. Download [`MEMOIR-Windows.zip`](https://github.com/thottadijaswanth/Memoir/releases/latest/download/MEMOIR-Windows.zip).
2. Extract the entire ZIP archive to a folder on your PC (e.g., `C:\Users\<YourName>\Apps\MEMOIR\`).
   > **Important:** Keep `memoir.exe` together with all `.dll` files and the `data\` directory in the same folder.
3. Run `memoir.exe`. *(On first launch, Windows SmartScreen may ask for confirmation for unsigned open-source executables — click **More info > Run anyway**.)*

---

## Google Drive Sync Setup & Usage

1. Open **Settings > Google Drive Sync > Connect** and sign in with your own Google account.
2. MEMOIR requests only `drive.appdata` (hidden app-specific Drive folder) and `email`.
3. Changes sync automatically after saving, on app startup, and when connectivity is restored.
4. You can disconnect at any time in **Settings > Google Drive Sync > Disconnect** or via [myaccount.google.com/permissions](https://myaccount.google.com/permissions).

> **For developers building from source:** Follow [docs/GOOGLE_OAUTH_SETUP.md](docs/GOOGLE_OAUTH_SETUP.md) to configure your own Google Cloud OAuth Client IDs via `--dart-define` or GitHub Secrets. Never commit credentials to Git.

---

## Troubleshooting

- **"Windows Google OAuth Client ID is not configured in this build"**: The Windows binary was built without `MEMOIR_GOOGLE_WINDOWS_CLIENT_ID`. Offline journaling and `.memoirbackup` export/restore still work fully; rebuild with `--dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_ID=...` (or configure GitHub Secrets for CI releases) to enable Windows Drive sync.
- **Windows fails to start after extracting `memoir.exe`:** Make sure you extracted the **entire** `MEMOIR-Windows.zip` folder, including `flutter_windows.dll`, `sqlite3mc.dll`, plugin DLLs, and `data/`.
- **Biometrics stopped working on Android after adding/removing a fingerprint:** Android automatically invalidates hardware-bound biometric keys on enrollment changes. Unlock with your password and re-enable biometric unlock in **Settings > Security**.
- **Forgotten password:** Tap **Recover with recovery key** on the Lock screen and enter your 32-character recovery key.

---

## Known Limitations

- Windows Hello (`UserConsentVerifier`) does not expose a per-prompt hardware `CryptoObject` API like Android Keystore; it gates releasing a DPAPI / Credential-Manager-protected biometric key wrapper.
- Decrypted strings actively loaded in Flutter's text editor remain in Dart VM memory until garbage-collected; `Uint8List` key buffers are explicitly zeroed on lock.
- Public Google OAuth sign-in for external users requires publishing/verifying the Google Cloud OAuth Consent Screen (otherwise Google restricts sign-in to configured test users).

---

## Building From Source

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter build windows --release
```

See [docs/GOOGLE_OAUTH_SETUP.md](docs/GOOGLE_OAUTH_SETUP.md) for `--dart-define` OAuth flags and Android release signing.

---

## License

This repository currently includes an [MIT License](LICENSE) as a standard permissive open-source license. If you prefer a different license (or private/all-rights-reserved terms), replace `LICENSE` accordingly.
