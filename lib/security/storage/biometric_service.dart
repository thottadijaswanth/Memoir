import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/storage/secure_key_store.dart';

enum BiometricSupportStatus {
  available,
  notEnrolled,
  unavailable,
}

class BiometricOutcome {
  const BiometricOutcome._({
    required this.success,
    this.session,
    this.errorMessage,
    this.invalidated = false,
  });

  final bool success;
  final VaultSession? session;
  final String? errorMessage;
  final bool invalidated;

  factory BiometricOutcome.ok([VaultSession? session]) =>
      BiometricOutcome._(success: true, session: session);

  factory BiometricOutcome.fail(
    String message, {
    bool invalidated = false,
  }) =>
      BiometricOutcome._(
        success: false,
        errorMessage: message,
        invalidated: invalidated,
      );
}

/// Manages biometric authorization and cryptographic wrapping of the Master Encryption Key.
///
/// - Android: uses `AndroidKeyStore` + `BiometricPrompt` (`CryptoObject`) so the OS
///   hardware keystore only releases the AES-GCM cipher after biometric verification,
///   and automatically invalidates the key if biometric enrollment changes.
/// - Windows: uses `local_auth` (Windows Hello) to authorize unwrapping a Credential
///   Manager / DPAPI-protected biometric wrapping key (`FlutterSecureStorage`), then
///   decrypting the wrapped MEK with AES-256-GCM.
class BiometricService {
  BiometricService({
    required this._keyStore,
    required this._crypto,
    LocalAuthentication? localAuth,
    FlutterSecureStorage? secureStorage,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _secureStorage = secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(resetOnError: false),
             wOptions: WindowsOptions(),
           );

  final SecureKeyStore _keyStore;
  final CryptoEngine _crypto;
  final LocalAuthentication _localAuth;
  final FlutterSecureStorage _secureStorage;

  static const _channel = MethodChannel('app.memoir.journal/biometric_crypto');
  static const _winBioKekKey = 'memoir_win_bio_kek_v1';
  static const _bioAad = 'memoir:mek:biometric:v1';

  Future<BiometricSupportStatus> checkSupport() async {
    try {
      if (Platform.isAndroid) {
        final status = await _channel.invokeMethod<String>('checkSupport');
        return switch (status) {
          'available' => BiometricSupportStatus.available,
          'notEnrolled' => BiometricSupportStatus.notEnrolled,
          _ => BiometricSupportStatus.unavailable,
        };
      }
      if (Platform.isWindows) {
        final supported = await _localAuth.isDeviceSupported();
        if (!supported) return BiometricSupportStatus.unavailable;
        final canCheck = await _localAuth.canCheckBiometrics;
        return canCheck
            ? BiometricSupportStatus.available
            : BiometricSupportStatus.unavailable;
      }
      return BiometricSupportStatus.unavailable;
    } catch (_) {
      return BiometricSupportStatus.unavailable;
    }
  }

  Future<bool> isEnabled() async {
    final enabled = await _keyStore.isBiometricEnabled();
    if (!enabled) return false;
    if (Platform.isAndroid) {
      try {
        final hasKey =
            await _channel.invokeMethod<bool>('hasBiometricKey') ?? false;
        if (!hasKey) {
          await _keyStore.clearBiometric();
          return false;
        }
      } catch (_) {}
    }
    return true;
  }

  /// Enables biometric unlock by wrapping the active session's MEK under a biometric-gated key.
  Future<BiometricOutcome> enable(VaultSession session) async {
    final mek = session.exportMasterKeyCopy();
    try {
      if (Platform.isAndroid) {
        final result = await _channel.invokeMapMethod<String, dynamic>(
          'enrollBiometric',
          {'mek': mek},
        );
        if (result == null) {
          return BiometricOutcome.fail('Biometric setup was cancelled.');
        }
        await _keyStore.saveBiometricBlob({
          'platform': 'android',
          'iv': result['iv'],
          'cipherText': result['cipherText'],
        });
        return BiometricOutcome.ok();
      }

      if (Platform.isWindows) {
        final ok = await _localAuth.authenticate(
          localizedReason: 'Verify Windows Hello to enable quick unlock for MEMOIR',
          biometricOnly: false,
        );
        if (!ok) {
          return BiometricOutcome.fail('Windows Hello verification was cancelled.');
        }
        final bioKek = _crypto.randomBytes(32);
        try {
          final wrapped = await _crypto.encryptBytes(
            plaintext: mek,
            key: SecretKey(bioKek),
            aad: utf8.encode(_bioAad),
          );
          await _secureStorage.write(
            key: _winBioKekKey,
            value: base64Encode(bioKek),
          );
          await _keyStore.saveBiometricBlob({
            'platform': 'windows',
            'wrapped': wrapped.toJson(),
          });
          return BiometricOutcome.ok();
        } finally {
          bioKek.fillRange(0, bioKek.length, 0);
        }
      }

      return BiometricOutcome.fail('Biometrics are not supported on this platform.');
    } on PlatformException catch (e) {
      return BiometricOutcome.fail(
        e.message ?? 'Could not enable biometric unlock.',
      );
    } finally {
      mek.fillRange(0, mek.length, 0);
    }
  }

  /// Disables biometric unlock and deletes all biometric key wrappers immediately.
  Future<void> disable() async {
    await _keyStore.clearBiometric();
    await _secureStorage.delete(key: _winBioKekKey);
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('clearBiometricKey');
      } catch (_) {}
    }
  }

  /// Authenticates via biometrics and cryptographically unwraps the MEK into a [VaultSession].
  Future<BiometricOutcome> unlock() async {
    final blob = await _keyStore.loadBiometricBlob();
    if (blob == null) {
      return BiometricOutcome.fail('Biometric unlock is not configured.');
    }

    try {
      if (Platform.isAndroid && blob['platform'] == 'android') {
        final mekList = await _channel.invokeMethod<Uint8List>(
          'unlockWithBiometric',
          {
            'iv': blob['iv'],
            'cipherText': blob['cipherText'],
          },
        );
        if (mekList == null) {
          return BiometricOutcome.fail('Biometric authentication was cancelled.');
        }
        try {
          final session = await _crypto.createSessionFromMek(mekList);
          return BiometricOutcome.ok(session);
        } finally {
          mekList.fillRange(0, mekList.length, 0);
        }
      }

      if (Platform.isWindows && blob['platform'] == 'windows') {
        final ok = await _localAuth.authenticate(
          localizedReason: 'Unlock MEMOIR with Windows Hello',
          biometricOnly: false,
        );
        if (!ok) {
          return BiometricOutcome.fail('Windows Hello verification was cancelled.');
        }
        final kekB64 = await _secureStorage.read(key: _winBioKekKey);
        if (kekB64 == null) {
          await disable();
          return BiometricOutcome.fail(
            'Biometric key is no longer available. Please unlock with your password.',
            invalidated: true,
          );
        }
        final kekBytes = Uint8List.fromList(base64Decode(kekB64));
        try {
          final payload = EncryptedPayload.fromJson(
            blob['wrapped'] as Map<String, dynamic>,
          );
          final mek = await _crypto.decryptBytes(
            payload: payload,
            key: SecretKey(kekBytes),
            aad: utf8.encode(_bioAad),
          );
          try {
            final session = await _crypto.createSessionFromMek(mek);
            return BiometricOutcome.ok(session);
          } finally {
            mek.fillRange(0, mek.length, 0);
          }
        } finally {
          kekBytes.fillRange(0, kekBytes.length, 0);
        }
      }

      return BiometricOutcome.fail('Biometric configuration mismatch.');
    } on PlatformException catch (e) {
      if (e.code == 'KEY_INVALIDATED') {
        await disable();
        return BiometricOutcome.fail(
          'Biometrics changed on this device. Please unlock with your password and re-enable.',
          invalidated: true,
        );
      }
      if (e.code == 'CANCELLED') {
        return BiometricOutcome.fail('Authentication cancelled.');
      }
      return BiometricOutcome.fail(
        e.message ?? 'Biometric unlock failed. Use your password instead.',
      );
    } catch (_) {
      return BiometricOutcome.fail(
        'Biometric unlock failed. Please unlock with your password.',
      );
    }
  }

  /// Enables or disables Android FLAG_SECURE so app switcher thumbnails and screenshots are blocked.
  Future<void> setAndroidScreenPrivacy(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setScreenSecurity', {'enabled': enabled});
    } catch (_) {}
  }
}
