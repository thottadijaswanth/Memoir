# MEMOIR Privacy Policy

**Last updated:** November 29, 2026

MEMOIR (*"Your quiet space."*) is a private, offline-first personal journaling application for Android and Windows. Your privacy is the foundation of the application's design: MEMOIR is built so that neither the developer nor any third party can read your diary entries.

---

## 1. No Developer Servers & Zero Telemetry

- MEMOIR does **not** operate any backend servers, cloud databases, user accounts, or analytics endpoints.
- MEMOIR contains **zero** advertising SDKs, **zero** behavioral tracking or telemetry, **zero** crash-reporting services that upload content, and **zero** third-party AI processing of your writing.
- Fonts (`Lora` and `Inter`) are bundled offline inside the application so no font requests are made to external servers.

---

## 2. Client-Side Encryption Architecture

All encryption and decryption happen strictly on your device before data is written to disk or uploaded to your personal Google Drive:

- **Master Encryption Key (MEK):** When you create a vault, MEMOIR generates a random 256-bit Master Encryption Key on your device.
- **Password Key Derivation:** Your password is never stored anywhere. MEMOIR derives a key-encryption key using **Argon2id** (32 MiB memory, 3 iterations, parallelism 2) with a unique random 16-byte salt and wraps the MEK with **AES-256-GCM**.
- **Recovery Key:** MEMOIR generates an independent 160-bit recovery key (32 Crockford Base32 characters) that wraps the same MEK via Argon2id and AES-256-GCM so you can reset a forgotten password locally without losing your entries.
- **Encrypted Content & Attachments:** Diary entries (titles, rich-text bodies, search text, tags, moods, timestamps), image attachments, and `.memoirbackup` archives are encrypted using **AES-256-GCM** with unique random 96-bit nonces and context-bound Additional Authenticated Data (AAD).

---

## 3. What Is Stored Locally on Your Device

MEMOIR stores the following files locally in your device's application storage:

- **Encrypted Local Database (`memoir_vault.sqlite`):** Encrypted at rest using **SQLite3MultipleCiphers** with an HKDF-SHA256 subkey derived from your unlocked MEK.
- **Encrypted Image Attachments (`encrypted_attachments/*.enc`):** Compressed in memory and written to disk only as AES-256-GCM ciphertext.
- **Key Envelope Metadata (`vault_envelope.json` & OS Secure Storage):** Contains only random salts, Argon2id parameters, and AES-256-GCM-wrapped key ciphertexts — never plaintext passwords, recovery keys, or unwrapped master keys.
- **Platform Secure Storage:** Uses Android Keystore / Encrypted storage on Android and Windows Credential Manager / DPAPI on Windows to store the encrypted key envelope, optional OAuth refresh/access tokens, and optional biometric wrapping metadata.
- **Optional Biometrics:** On Android, biometric unlock uses `AndroidKeyStore` + `BiometricPrompt` (`CryptoObject`) and never stores fingerprint images or biometric templates. On Windows, Windows Hello (`local_auth`) authorizes releasing a DPAPI-protected biometric key wrapper.
- **Screen Privacy (Android):** MEMOIR enables `FLAG_SECURE` on Android to prevent journal contents from appearing in app-switcher thumbnails or screenshots.

---

## 4. Google Drive Synchronization & Google OAuth

Google Drive synchronization is **optional**. If you choose to connect your own Google account in **Settings > Google Drive Sync**:

- **Authentication:** MEMOIR uses Google OAuth 2.0 (`google_sign_in` on Android; OAuth 2.0 PKCE loopback on Windows). MEMOIR never sees or asks for your Google password.
- **Requested Scopes:** MEMOIR requests only the least-privileged permissions needed:
  - `https://www.googleapis.com/auth/drive.appdata` — allows MEMOIR to create and manage files **only** inside its own hidden Application Data Folder (`appDataFolder`). MEMOIR **cannot** view, read, modify, or delete any other files or folders in your Google Drive.
  - `email` — used solely to display which Google account is currently connected in Settings.
- **What Google Drive Receives:** MEMOIR uploads only opaque AES-256-GCM encrypted files (`entry_<uuid>.enc`, `att_<uuid>.enc`, and `memoir_vault_envelope_v1.json`) inside `appDataFolder`. Entry titles, diary text, tags, moods, and photo contents are encrypted client-side before upload.
- **Metadata Visible to Google Infrastructure:** Standard file metadata in `appDataFolder` — file existence, opaque UUID filenames, encrypted byte sizes, modification timestamps, and opaque sync properties (`memoirType`, `memoirId`, `memoirRev`).

---

## 5. What MEMOIR Can and Cannot Access

- **MEMOIR can access (locally while unlocked):** Your decrypted journal entries, tags, moods, calendar dates, and attached images solely on your device in order to display, edit, search, export, and encrypt them for you.
- **MEMOIR and its developer cannot access:** Your password, your recovery key, your decrypted journal content, your encrypted Google Drive files, or any files in your Google Drive outside `appDataFolder`.

---

## 6. How to Disconnect Google Drive & Delete Your Data

- **Disconnect Google Drive:** Open **Settings > Google Drive Sync > Disconnect**. This clears locally cached OAuth tokens. You can also revoke MEMOIR's access at any time from your Google Account permissions page: [https://myaccount.google.com/permissions](https://myaccount.google.com/permissions).
- **Delete Cloud Data:** In Google Drive on the web, open **Settings > Manage Apps > MEMOIR > Options > Delete hidden app data** to permanently erase all encrypted MEMOIR files from your Google Drive.
- **Delete Local Data:** Delete individual entries (or permanently delete them from **Journal > Trash**), or uninstall MEMOIR / clear application data on Android (`Settings > Apps > MEMOIR > Storage`) or Windows (`%APPDATA%\MEMOIR`).

---

## 7. Third-Party Services

The only third-party service MEMOIR communicates with is **Google LLC** (Google OAuth 2.0 and Google Drive API), and **only** when you explicitly sign in with Google to enable synchronization. Google's handling of your Google Account and Drive storage is governed by the [Google Privacy Policy](https://policies.google.com/privacy).

---

## 8. Contact

If you have privacy or security questions regarding MEMOIR, please open an issue on the official GitHub repository:

- GitHub Repository: [https://github.com/thottadijaswanth/Memoir](https://github.com/thottadijaswanth/Memoir)
- Privacy & Security Reports: [https://github.com/thottadijaswanth/Memoir/issues](https://github.com/thottadijaswanth/Memoir/issues)
