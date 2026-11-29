import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/security/storage/secure_key_store.dart';

class _MemorySecureKeyStore extends SecureKeyStore {
  Map<String, dynamic>? blob;
  bool enabledFlag = false;
  bool throwOnLoadBlob = false;
  bool cleared = false;

  @override
  Future<void> saveBiometricBlob(Map<String, dynamic> blob) async {
    this.blob = Map<String, dynamic>.from(blob);
    enabledFlag = true;
    cleared = false;
  }

  @override
  Future<Map<String, dynamic>?> loadBiometricBlob() async {
    if (throwOnLoadBlob) {
      throw PlatformException(
        code: 'STORAGE_READ_ERROR',
        message: 'KeyStore read failed',
      );
    }
    return blob == null ? null : Map<String, dynamic>.from(blob!);
  }

  @override
  Future<bool> isBiometricEnabled() async {
    return enabledFlag && blob != null;
  }

  @override
  Future<void> clearBiometric() async {
    blob = null;
    enabledFlag = false;
    cleared = true;
  }
}

class _FakeFlutterSecureStorage extends FlutterSecureStorage {
  _FakeFlutterSecureStorage() : super();

  final Map<String, String> _values = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _values[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _values.remove(key);
  }
}

class _FakeLocalAuth implements LocalAuthentication {
  bool supported = true;
  bool canCheck = true;
  bool authResult = true;

  @override
  Future<bool> isDeviceSupported() async => supported;

  @override
  Future<bool> get canCheckBiometrics async => canCheck;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #authenticate) {
      return Future<bool>.value(authResult);
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);

  group('BiometricService (Android channel)', () {
    const channelName = 'app.memoir.journal/biometric_crypto_test';
    const channel = MethodChannel(channelName);
    late _MemorySecureKeyStore store;
    late BiometricService service;

    setUp(() {
      store = _MemorySecureKeyStore();
      service = BiometricService(
        keyStore: store,
        crypto: crypto,
        secureStorage: _FakeFlutterSecureStorage(),
        channel: channel,
        isAndroidPlatform: true,
        isWindowsPlatform: false,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('maps checkSupport responses cleanly', () async {
      var nativeStatus = 'available';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'checkSupport') return nativeStatus;
            return null;
          });

      expect(await service.checkSupport(), BiometricSupportStatus.available);
      nativeStatus = 'notEnrolled';
      expect(await service.checkSupport(), BiometricSupportStatus.notEnrolled);
      nativeStatus = 'unavailable';
      expect(await service.checkSupport(), BiometricSupportStatus.unavailable);
    });

    test('enrolls and unlocks combined_crypto & cred_timed modes cleanly', () async {
      final created = await crypto.createVault(password: 'bio-pass-12345');
      final originalMek = created.session.exportMasterKeyCopy();
      Uint8List? wrappedCopy;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'enrollBiometric') {
              final args = Map<String, dynamic>.from(call.arguments as Map);
              wrappedCopy = Uint8List.fromList(args['mek'] as Uint8List);
              final mode = (args['mode'] as String?) ?? 'combined_crypto';
              return <String, dynamic>{
                'mode': mode,
                'iv': base64Encode(List<int>.filled(12, 7)),
                'cipherText': base64Encode(List<int>.filled(48, 9)),
              };
            }
            if (call.method == 'hasBiometricKey') {
              final args = Map<String, dynamic>.from(call.arguments as Map);
              return args['mode'] == 'combined_crypto' ||
                  args['mode'] == 'cred_timed';
            }
            if (call.method == 'unlockWithBiometric') {
              return wrappedCopy;
            }
            return null;
          });

      final enrollRes = await service.enable(created.session);
      expect(enrollRes.success, isTrue);
      expect(store.blob?['mode'], 'combined_crypto');
      expect(await service.isEnabled(), isTrue);

      final unlockRes = await service.unlock();
      expect(unlockRes.success, isTrue);
      expect(unlockRes.session!.exportMasterKeyCopy(), equals(originalMek));
      unlockRes.session!.dispose();

      // Explicit device credential mode
      final credEnroll = await service.enable(
        created.session,
        preferDeviceCredential: true,
      );
      expect(credEnroll.success, isTrue);
      expect(store.blob?['mode'], 'cred_timed');
      expect(await service.isEnabled(), isTrue);

      final credUnlock = await service.unlock();
      expect(credUnlock.success, isTrue);
      expect(credUnlock.session!.exportMasterKeyCopy(), equals(originalMek));
      credUnlock.session!.dispose();
      created.session.dispose();
    });

    test('supports legacy Android blobs without mode and List<int> codec output', () async {
      final created = await crypto.createVault(password: 'legacy-pass-123');
      final originalMek = created.session.exportMasterKeyCopy();
      created.session.dispose();

      await store.saveBiometricBlob({
        'platform': 'android',
        'iv': base64Encode(List<int>.filled(12, 1)),
        'cipherText': base64Encode(List<int>.filled(48, 2)),
      });

      String? passedMode = 'SENTINEL';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'hasBiometricKey') return true;
            if (call.method == 'unlockWithBiometric') {
              final args = Map<String, dynamic>.from(call.arguments as Map);
              passedMode = args['mode'] as String?;
              return originalMek.toList();
            }
            return null;
          });

      expect(await service.isEnabled(), isTrue);
      final outcome = await service.unlock();
      expect(passedMode, isNull);
      expect(outcome.success, isTrue);
      expect(outcome.session!.exportMasterKeyCopy(), equals(originalMek));
      outcome.session!.dispose();
    });

    test('succeeds when MethodChannel returns UnmodifiableUint8ListView (Android StandardMessageCodec)', () async {
      final created = await crypto.createVault(password: 'unmodifiable-view-pw');
      final originalMek = created.session.exportMasterKeyCopy();
      created.session.dispose();

      await store.saveBiometricBlob({
        'platform': 'android',
        'mode': 'combined_crypto',
        'iv': base64Encode(List<int>.filled(12, 3)),
        'cipherText': base64Encode(List<int>.filled(48, 4)),
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'unlockWithBiometric') {
              return Uint8List.fromList(originalMek).asUnmodifiableView();
            }
            return null;
          });

      final outcome = await service.unlock();
      expect(outcome.success, isTrue);
      expect(outcome.errorMessage, isNull);
      expect(outcome.session!.exportMasterKeyCopy(), equals(originalMek));
      outcome.session!.dispose();
    });

    test('handles KEY_INVALIDATED, CANCELLED, and storage read errors safely', () async {
      await store.saveBiometricBlob({
        'platform': 'android',
        'mode': 'strong_crypto',
        'iv': 'abc',
        'cipherText': 'def',
      });

      var errorToThrow = PlatformException(code: 'CANCELLED', message: 'User canceled');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'clearBiometricKey') return null;
            if (call.method == 'unlockWithBiometric') throw errorToThrow;
            return null;
          });

      final cancelled = await service.unlock();
      expect(cancelled.success, isFalse);
      expect(cancelled.invalidated, isFalse);
      expect(cancelled.errorMessage, 'Authentication cancelled.');
      expect(store.cleared, isFalse);

      errorToThrow = PlatformException(
        code: 'KEY_INVALIDATED',
        message: 'Device biometrics changed.',
      );
      final invalidated = await service.unlock();
      expect(invalidated.success, isFalse);
      expect(invalidated.invalidated, isTrue);
      expect(store.cleared, isTrue);

      // Storage read exception during unlock must be caught cleanly inside BiometricService
      store.throwOnLoadBlob = true;
      final readErr = await service.unlock();
      expect(readErr.success, isFalse);
      expect(readErr.errorMessage, isNotNull);
    });
  });

  group('BiometricService (Windows Hello preservation)', () {
    test('enables and unlocks via LocalAuthentication + encrypted wrapper', () async {
      final store = _MemorySecureKeyStore();
      final secStorage = _FakeFlutterSecureStorage();
      final localAuth = _FakeLocalAuth();
      final service = BiometricService(
        keyStore: store,
        crypto: crypto,
        localAuth: localAuth,
        secureStorage: secStorage,
        isAndroidPlatform: false,
        isWindowsPlatform: true,
      );

      final created = await crypto.createVault(password: 'windows-pw-123');
      final expectedMek = created.session.exportMasterKeyCopy();

      final enroll = await service.enable(created.session);
      expect(enroll.success, isTrue);
      expect(store.blob?['platform'], 'windows');

      final unlock = await service.unlock();
      expect(unlock.success, isTrue);
      expect(unlock.session!.exportMasterKeyCopy(), equals(expectedMek));

      unlock.session!.dispose();
      created.session.dispose();
    });
  });
}
