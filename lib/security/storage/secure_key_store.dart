import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists non-plaintext cryptographic envelopes, OAuth tokens, and biometric blobs
/// using platform secure storage (Android Keystore / Windows Credential Manager + DPAPI)
/// with a non-sensitive fallback mirror of the encrypted KeyEnvelope on disk for recovery.
class SecureKeyStore {
  SecureKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
            wOptions: WindowsOptions(),
          );

  final FlutterSecureStorage _storage;

  static const _envelopeKey = 'memoir_key_envelope_v1';
  static const _biometricWrapKey = 'memoir_bio_wrapped_mek_v1';
  static const _biometricEnabledKey = 'memoir_bio_enabled_v1';
  static const _oauthTokenKey = 'memoir_google_oauth_tokens_v1';
  static const _autoLockMinutesKey = 'memoir_autolock_minutes_v1';
  static const _themeModeKey = 'memoir_theme_mode_v1';

  Future<void> saveEnvelope(KeyEnvelope envelope) async {
    final raw = envelope.toJsonString();
    await _storage.write(key: _envelopeKey, value: raw);
    // Also persist encrypted envelope metadata to app support directory so
    // offline recovery remains available even if OS credential cache is cleared.
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, 'vault_envelope.json'));
    await file.writeAsString(raw, flush: true);
  }

  Future<KeyEnvelope?> loadEnvelope() async {
    try {
      final raw = await _storage.read(key: _envelopeKey);
      if (raw != null && raw.isNotEmpty) {
        return KeyEnvelope.fromJsonString(raw);
      }
    } catch (_) {
      // Fall back to local encrypted envelope file if secure storage failed.
    }

    try {
      final dir = await getApplicationSupportDirectory();
      final file = File(p.join(dir.path, 'vault_envelope.json'));
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.isNotEmpty) {
          return KeyEnvelope.fromJsonString(raw);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> hasVault() async => (await loadEnvelope()) != null;

  Future<void> saveBiometricBlob(Map<String, dynamic> blob) async {
    await _storage.write(key: _biometricWrapKey, value: jsonEncode(blob));
    await _storage.write(key: _biometricEnabledKey, value: 'true');
  }

  Future<Map<String, dynamic>?> loadBiometricBlob() async {
    final raw = await _storage.read(key: _biometricWrapKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> isBiometricEnabled() async {
    try {
      final flag = await _storage.read(key: _biometricEnabledKey);
      final blob = await _storage.read(key: _biometricWrapKey);
      return flag == 'true' && blob != null && blob.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearBiometric() async {
    await _storage.delete(key: _biometricWrapKey);
    await _storage.delete(key: _biometricEnabledKey);
  }

  Future<void> saveOAuthTokens(Map<String, dynamic> tokensJson) async {
    await _storage.write(key: _oauthTokenKey, value: jsonEncode(tokensJson));
  }

  Future<Map<String, dynamic>?> loadOAuthTokens() async {
    final raw = await _storage.read(key: _oauthTokenKey);
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  Future<void> clearOAuthTokens() async {
    await _storage.delete(key: _oauthTokenKey);
  }

  Future<void> saveAutoLockMinutes(int minutes) async {
    await _storage.write(key: _autoLockMinutesKey, value: minutes.toString());
  }

  Future<int> loadAutoLockMinutes() async {
    final raw = await _storage.read(key: _autoLockMinutesKey);
    return int.tryParse(raw ?? '') ?? 5;
  }

  Future<void> saveThemeMode(String mode) async {
    await _storage.write(key: _themeModeKey, value: mode);
  }

  Future<String> loadThemeMode() async {
    return (await _storage.read(key: _themeModeKey)) ?? 'dark';
  }
}
