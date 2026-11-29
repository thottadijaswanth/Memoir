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

/// Manages biometric / device credential authorization and cryptographic wrapping
/// of the Master Encryption Key.
///
/// - Android: uses `AndroidKeyStore` + `BiometricPrompt` (`CryptoObject` for
///   `BIOMETRIC_STRONG` / combined `BIOMETRIC_STRONG | DEVICE_CREDENTIAL` on API 30+,
///   and timed hardware-keystore keys for `DEVICE_CREDENTIAL` fallback on API 24-29
///   or non-Class-3 devices).
/// - Windows: uses `local_auth` (Windows Hello) to authorize unwrapping a Credential
///   Manager / DPAPI-protected biometric wrapping key (`FlutterSecureStorage`), then
///   decrypting the wrapped MEK with AES-256-GCM.
class BiometricService {
  BiometricService({
    required this._keyStore,
    required this._crypto,
    LocalAuthentication? localAuth,
    FlutterSecureStorage? secureStorage,
    MethodChannel? channel,
    bool? isAndroidPlatform,
    bool? isWindowsPlatform,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _secureStorage = secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(resetOnError: false),
             wOptions: WindowsOptions(),
           ),
       _channel = channel ?? _defaultChannel,
       _isAndroid = isAndroidPlatform ?? Platform.isAndroid,
       _isWindows = isWindowsPlatform ?? Platform.isWindows;

  final SecureKeyStore _keyStore;
  final CryptoEngine _crypto;
  final LocalAuthentication _localAuth;
  final FlutterSecureStorage _secureStorage;
  final MethodChannel _channel;
  final bool _isAndroid;
  final bool _isWindows;

  static const _defaultChannel = MethodChannel('app.memoir.journal/biometric_crypto');
  static const _winBioKekKey = 'memoir_win_bio_kek_v1';
  static const _bioAad = 'memoir:mek:biometric:v1';

  Future<BiometricSupportStatus> checkSupport() async {
    try {
      if (_isAndroid) {
        final status = await _channel.invokeMethod<String>('checkSupport');
        return switch (status) {
          'available' => BiometricSupportStatus.available,
          'notEnrolled' => BiometricSupportStatus.notEnrolled,
          _ => BiometricSupportStatus.unavailable,
        };
      }
      if (_isWindows) {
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
    try {
      final enabled = await _keyStore.isBiometricEnabled();
      if (!enabled) return false;
      if (_isAndroid) {
        final blob = await _keyStore.loadBiometricBlob();
        if (blob == null || blob['platform'] != 'android') {
          await _keyStore.clearBiometric();
          return false;
        }
        final mode = blob['mode'] as String?;
        try {
          final hasKey = await _channel.invokeMethod<bool>(
                'hasBiometricKey',
                {if (mode != null && mode.isNotEmpty) 'mode': mode},
              ) ??
              false;
          if (!hasKey) {
            await _keyStore.clearBiometric();
            return false;
          }
        } catch (_) {}
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Enables biometric or device credential unlock by wrapping the active session's MEK.
  Future<BiometricOutcome> enable(
    VaultSession session, {
    bool preferDeviceCredential = false,
  }) async {
    final mek = session.exportMasterKeyCopy();
    try {
      if (_isAndroid) {
        final result = await _channel.invokeMapMethod<String, dynamic>(
          'enrollBiometric',
          {
            'mek': mek,
            if (preferDeviceCredential) 'mode': 'cred_timed',
          },
        );
        if (result == null) {
          return BiometricOutcome.fail('Biometric setup was cancelled.');
        }
        final iv = result['iv'];
        final cipherText = result['cipherText'];
        final mode = (result['mode'] as String?) ?? 'strong_crypto';
        if (iv is! String || iv.isEmpty || cipherText is! String || cipherText.isEmpty) {
          return BiometricOutcome.fail('Could not enable biometric unlock.');
        }
        await _keyStore.saveBiometricBlob({
          'platform': 'android',
          'mode': mode,
          'iv': iv,
          'cipherText': cipherText,
        });
        return BiometricOutcome.ok();
      }

      if (_isWindows) {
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
      if (e.code == 'CANCELLED') {
        return BiometricOutcome.fail('Biometric setup was cancelled.');
      }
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
    if (_isWindows) {
      try {
        await _secureStorage.delete(key: _winBioKekKey);
      } catch (_) {}
    }
    if (_isAndroid) {
      try {
        await _channel.invokeMethod<void>('clearBiometricKey');
      } catch (_) {}
    }
  }

  /// Authenticates via biometrics or device credentials and unwraps the MEK into a [VaultSession].
  Future<BiometricOutcome> unlock() async {
    try {
      final blob = await _keyStore.loadBiometricBlob();
      if (blob == null) {
        await _keyStore.clearBiometric();
        return BiometricOutcome.fail(
          'Biometric unlock is not configured. Please unlock with your password.',
          invalidated: true,
        );
      }

      if (_isAndroid && blob['platform'] == 'android') {
        final iv = blob['iv'];
        final cipherText = blob['cipherText'];
        final mode = blob['mode'];
        if (iv is! String || iv.isEmpty || cipherText is! String || cipherText.isEmpty) {
          await disable();
          return BiometricOutcome.fail(
            'Stored biometric key data is invalid. Please unlock with your password and re-enable.',
            invalidated: true,
          );
        }

        final rawMek = await _channel.invokeMethod<Object?>(
          'unlockWithBiometric',
          {
            'iv': iv,
            'cipherText': cipherText,
            if (mode is String && mode.isNotEmpty) 'mode': mode,
          },
        );
        if (rawMek == null) {
          return BiometricOutcome.fail('Biometric authentication was cancelled.');
        }
        final Uint8List mekList;
        if (rawMek is Uint8List) {
          mekList = rawMek;
        } else if (rawMek is List) {
          mekList = Uint8List.fromList(rawMek.cast<int>());
        } else {
          return BiometricOutcome.fail(
            'Biometric unlock failed. Please unlock with your password.',
          );
        }
        try {
          final session = await _crypto.createSessionFromMek(mekList);
          return BiometricOutcome.ok(session);
        } finally {
          // On Android release builds, StandardMessageCodec decodes ByteArray into
          // an _UnmodifiableUint8ArrayView; only wipe if the buffer is mutable.
          try {
            mekList.fillRange(0, mekList.length, 0);
          } on UnsupportedError {
            // Unmodifiable view from platform codec cannot be mutated in Dart.
          }
        }
      }

      if (_isWindows && blob['platform'] == 'windows') {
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
          'Biometrics or device lock changed on this device. Please unlock with your password and re-enable.',
          invalidated: true,
        );
      }
      if (e.code == 'CANCELLED') {
        return BiometricOutcome.fail('Authentication cancelled.');
      }
      if (e.code == 'UNAVAILABLE') {
        return BiometricOutcome.fail(
          e.message ?? 'Biometrics or device lock are unavailable. Unlock with your password.',
        );
      }
      return BiometricOutcome.fail(
        e.message ?? 'Biometric unlock failed. Use your password instead.',
      );
    } on VaultCryptoException catch (e) {
      await disable();
      return BiometricOutcome.fail(e.message, invalidated: true);
    } catch (_) {
      return BiometricOutcome.fail(
        'Biometric unlock failed. Please unlock with your password.',
      );
    }
  }

  /// Enables or disables Android FLAG_SECURE so app switcher thumbnails and screenshots are blocked.
  Future<void> setAndroidScreenPrivacy(bool enabled) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setScreenSecurity', {'enabled': enabled});
    } catch (_) {}
  }
}
