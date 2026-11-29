# Google Cloud OAuth & Drive App Data Setup Guide

MEMOIR connects each user directly to their **own** Google Drive `appDataFolder` (`https://www.googleapis.com/auth/drive.appdata` scope). No developer Google account or central backend server is used.

Because OAuth 2.0 Client IDs belong to the app publisher's Google Cloud project, follow these steps once to enable Google Drive sync in your own builds or releases:

## Step 1: Create a Google Cloud Project & Enable Drive API
1. Open [Google Cloud Console](https://console.cloud.google.com/).
2. Create a new project (e.g., `MEMOIR Journal`).
3. Go to **APIs & Services > Library**, search for **Google Drive API**, and click **Enable**.

## Step 2: Configure the OAuth Consent Screen
1. Go to **APIs & Services > OAuth consent screen** (or **Google Auth Platform > Branding / Audience**).
2. Choose **External** user type (so any user with a Google account can connect their own Drive).
3. Set App Name to `MEMOIR` and fill in your support/developer email.
4. Under **Data Access / Scopes**, add:
   - `https://www.googleapis.com/auth/drive.appdata` (non-sensitive App Data Folder scope)
   - `email`
5. While in **Testing** mode, add your test Google accounts under **Test users**. When ready for public users, submit for Google OAuth verification (note `drive.appdata` is generally simpler to verify than full `drive` scope).

## Step 3: Create OAuth Client IDs
### A. Windows (Desktop App + Loopback PKCE)
1. Open the **same** Google Cloud project used for your Android app (e.g., `memoir-516204`) so both Android and Windows share the same `appDataFolder` Drive space.
2. Go to **Credentials > Create Credentials > OAuth client ID**.
3. Application type: **Desktop app**. Name it `MEMOIR Windows`.
4. Copy the **Client ID** and **Client Secret** (Google's OAuth token endpoint expects the Desktop client secret even with PKCE `S256` on installed desktop apps; per RFC 8252 it identifies the public desktop client rather than acting as a confidential server secret).
5. Pass them at build/run time via `--dart-define` (never commit them to git):
   ```powershell
   flutter run -d windows `
     --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_ID="YOUR_WINDOWS_CLIENT_ID" `
     --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_SECRET="YOUR_WINDOWS_CLIENT_SECRET"
   ```
   Or for a Windows release build:
   ```powershell
   flutter build windows --release `
     --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_ID="YOUR_WINDOWS_CLIENT_ID" `
     --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_SECRET="YOUR_WINDOWS_CLIENT_SECRET"
   ```

### B. Android (Google Sign-In)
1. Generate your release keystore SHA-1 (and debug keystore SHA-1 for testing):
   ```bash
   keytool -list -v -keystore android/app/release.keystore -alias memoir
   ```
2. Go to **Credentials > Create Credentials > OAuth client ID**.
3. Application type: **Android**.
   - Package name: `app.memoir.journal`
   - SHA-1 certificate fingerprint: paste your keystore SHA-1.
4. *(Optional)* If you use a Web/Server Client ID for `google_sign_in` token verification, pass `--dart-define=MEMOIR_GOOGLE_ANDROID_SERVER_CLIENT_ID="..."`.

## Step 4: GitHub Actions Secrets (for Automated Releases)
Add these repository secrets in **GitHub > Settings > Secrets and variables > Actions**:
- `MEMOIR_GOOGLE_WINDOWS_CLIENT_ID`
- `MEMOIR_GOOGLE_WINDOWS_CLIENT_SECRET`
- `MEMOIR_GOOGLE_ANDROID_SERVER_CLIENT_ID` *(optional)*
- `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` *(for signed release APKs)*
