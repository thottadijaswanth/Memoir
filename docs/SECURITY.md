# MEMOIR Security Architecture

## 1. Envelope Encryption
- **Master Encryption Key (MEK):** 256-bit cryptographically random key generated on-device via `Random.secure()`.
- **Password Key Derivation:** **Argon2id** (`memory: 32 MiB`, `iterations: 3`, `parallelism: 2`, `hashLength: 32`) with a unique 16-byte random salt (`passwordSalt`), executed inside a background Dart isolate.
- **Recovery Key:** 160-bit cryptographically random key encoded in unambiguous Crockford Base32 (`XXXX-XXXX-...`, 32 chars). Protected independently via Argon2id (`recoverySalt`) and AES-256-GCM wrapping of the MEK.
- **Database Subkey:** Derived from MEK using **HKDF-SHA256** (`info: memoir-sqlcipher-db-v1`) to unlock the local SQLite3MultipleCiphers database (`PRAGMA key`).
- **Content & Attachment Encryption:** **AES-256-GCM** with fresh random 96-bit nonces and context-bound Additional Authenticated Data (`memoir:entry:<id>`, `memoir:attachment:<id>`, `memoir:backup:archive:v1`).

## 2. Local Storage & Privacy Controls
- Local database (`memoir_vault.sqlite`) is encrypted at rest using **SQLite3MultipleCiphers** (SQLCipher-compatible cipher engine). Opening the database verifies `PRAGMA cipher_version;` is non-empty.
- Image attachments are compressed in memory and written to disk exclusively as AES-256-GCM ciphertext (`<uuid>.enc`).
- Android `AndroidManifest.xml` disables OS cloud backup (`android:allowBackup="false"`) and `MainActivity.kt` applies `WindowManager.LayoutParams.FLAG_SECURE` by default so journal contents do not appear in Recents thumbnails or screenshots.
- Auto-lock clears the in-memory `VaultSession` and zeroes raw `Uint8List` key buffers.

## 3. Biometric Authentication
- **Android:** Uses `AndroidKeyStore` (`setUserAuthenticationRequired(true)`, `setInvalidatedByBiometricEnrollment(true)`) + `BiometricPrompt` with `CryptoObject(Cipher)`. Biometric verification cryptographically unwraps the MEK inside the hardware-backed keystore; changing enrolled fingerprints automatically invalidates the biometric key wrapper.
- **Windows:** Uses `local_auth` (Windows Hello) to authorize releasing a separate 256-bit biometric wrapping key stored in Windows Credential Manager / DPAPI (`flutter_secure_storage`), which decrypts the AES-256-GCM-wrapped MEK. Note: Windows `UserConsentVerifier` does not provide a per-prompt hardware `CryptoObject` equivalent to Android Keystore.
- Password and recovery key authentication remain independent and mandatory.

## 4. What Is Encrypted vs. What Remains Visible
- **Encrypted before leaving your device:** Entry titles, rich-text bodies, plaintext search index, tags, moods, template metadata, image attachments, and `.memoirbackup` archives.
- **Visible to Google Drive infrastructure:** The existence of opaque files inside your personal `appDataFolder` (`entry_<uuid>.enc`, `att_<uuid>.enc`, `memoir_vault_envelope_v1.json`), their encrypted byte sizes, modification timestamps, and opaque `appProperties` (`memoirType`, `memoirId`, `memoirRev`).
- **Honest Dart VM Memory Limitation:** While MEMOIR zeroes `Uint8List` key buffers (`fillRange(0, len, 0)`) upon locking, Dart `String` values (e.g., decrypted entry text while actively editing) are immutable and managed by the Dart garbage collector until reclaimed.

## 5. Logging & Telemetry
MEMOIR contains zero analytics SDKs, zero advertising SDKs, zero third-party AI APIs, and never logs passwords, recovery keys, master keys, OAuth tokens, or diary contents.
