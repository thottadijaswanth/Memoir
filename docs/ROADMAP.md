# MEMOIR — Development Roadmap

> *"Your quiet space."*

## Phase 1 — Project Foundation (Current)
- Flutter project configuration for Android (`app.memoir.journal`, minSdk 24) and Windows (`MEMOIR`).
- Bundled offline typography (`Lora` & `Inter`) and custom minimalist charcoal/brass branding.
- Design system: Dark charcoal primary theme, warm paper light theme, typography hierarchy, spacing, radii, dividers, and reusable widgets.
- Modular architecture (`app`, `core`, `domain`, `data`, `security`, `features`, `sync`).
- Adaptive navigation shell (Android minimal bottom navigation / Windows compact navigation rail + keyboard shortcuts).

## Phase 2 — Security Engine, Onboarding, and Lock Screen
- Envelope encryption (`CryptoEngine`): 256-bit Master Encryption Key (MEK), Argon2id password key derivation (isolate-backed), AES-256-GCM authenticated encryption, 160-bit unambiguous recovery key.
- Platform biometric gating: Android `BiometricPrompt` + `AndroidKeyStore` `CryptoObject` (`MethodChannel`) and Windows Hello via `local_auth` + credential-protected biometric key wrapper.
- Initial onboarding flow, password setup, recovery key generation & confirmation, optional biometric activation.
- Minimalist lock screen, configurable auto-lock policies, recovery flow, and change password flow.

## Phase 3 — Encrypted Local Database & Offline Journal
- `Drift` + `sqlite3` (`sqlite3mc` build hook / SQLCipher-compatible `PRAGMA key`) encrypted local database with schema migrations.
- Robust `JournalEntry` model supporting multiple entries per day, timezone-aware timestamps, soft deletion tombstones, revisions, and sync states.
- Debounced, non-intrusive autosave with subtle status pill.
- Rich-text editor (`flutter_quill`) + private local search across titles, decrypted text, and tags.

## Phase 4 — Complete Journal UI Experience
- Home screen: dynamic greeting, today's status, recent reflections, subtle sync indicator.
- Writing screen: spacious centered column, optional serif title, minimal toolbar, collapsible optional daily reflection template, focus mode.
- Timeline: chronological archive (Android list + Windows adaptive split view).
- Calendar: monthly/yearly view with subtle entry indicators and multi-entry support.
- Search & Settings screens with responsive mobile/desktop adaptation.

## Phase 5 — Google OAuth & Encrypted Drive Sync
- Modular `GoogleAuthService` (Android native Sign-In + Windows OAuth 2.0 PKCE loopback) configured via build-time `--dart-define` client IDs (zero hardcoded personal accounts/secrets).
- Google Drive `appDataFolder` storage with opaque IDs (no plaintext titles/tags/moods in filenames).
- Offline pending queue, debounced background sync, exponential backoff, conflict detection & preservation, side-by-side conflict resolution, and deletion sync.

## Phase 6 — Encrypted Image Attachments & Backup/Restore
- Local image picking, pure-Dart resizing/compression, AES-256-GCM encrypted attachment blobs, and Drive sync.
- Encrypted `.memoirbackup` export & validated non-destructive restore.

## Phase 7 — Refinement
- Optional "On This Day" reflections, restrained optional mood selector, optional encrypted tags, Windows keyboard shortcuts, reduced-motion awareness, accessibility, and graceful error handling.

## Phase 8 — Comprehensive Testing
- Unit, widget, integration, and security test suites verifying encryption, database cipher activation, key protection, sync/conflict resolution, backup integrity, and zero secret/content leakage.

## Phase 9 — Release & Distribution
- Android release APK (`MEMOIR-Android-v1.0.0.apk`), Windows Inno Setup installer (`MEMOIR-Windows-v1.0.0-Setup.exe`), GitHub Actions CI/release workflows, and complete documentation.
