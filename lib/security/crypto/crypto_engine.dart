import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/crypto/recovery_key.dart';
import 'package:uuid/uuid.dart';

/// Thrown when authentication or authenticated decryption fails.
class VaultCryptoException implements Exception {
  const VaultCryptoException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Holds the unlocked 256-bit Master Encryption Key in memory and wipes buffers on lock.
class VaultSession {
  VaultSession({
    required this._masterKeyBytes,
    required this._databaseKeyBytes,
  });

  final Uint8List _masterKeyBytes;
  final Uint8List _databaseKeyBytes;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  SecretKey get masterKey {
    if (_disposed) {
      throw const VaultCryptoException('Vault session is locked.');
    }
    return SecretKey(_masterKeyBytes);
  }

  /// Returns the 64-char hex passphrase derived via HKDF for SQLite3MultipleCiphers.
  String get databasePragmaHexKey {
    if (_disposed) {
      throw const VaultCryptoException('Vault session is locked.');
    }
    final sb = StringBuffer();
    for (final b in _databaseKeyBytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// Raw copy of MEK bytes for explicit biometric wrapping; caller must wipe after use.
  Uint8List exportMasterKeyCopy() {
    if (_disposed) {
      throw const VaultCryptoException('Vault session is locked.');
    }
    return Uint8List.fromList(_masterKeyBytes);
  }

  void dispose() {
    if (_disposed) return;
    _masterKeyBytes.fillRange(0, _masterKeyBytes.length, 0);
    _databaseKeyBytes.fillRange(0, _databaseKeyBytes.length, 0);
    _disposed = true;
  }
}

/// Client-side envelope cryptography using Argon2id, HKDF-SHA256, and AES-256-GCM.
class CryptoEngine {
  CryptoEngine({this.kdfParams = KdfParams.production});

  final KdfParams kdfParams;
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static const _pwMekAad = 'memoir:mek:pw:v1';
  static const _recMekAad = 'memoir:mek:recovery:v1';

  Uint8List randomBytes(int length) {
    final rng = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(length, (_) => rng.nextInt(256)),
    );
  }

  /// Creates a new vault envelope protected independently by [password] and a generated recovery key.
  Future<({KeyEnvelope envelope, String recoveryKey, VaultSession session})>
  createVault({required String password}) async {
    final mek = randomBytes(32);
    final pwSalt = randomBytes(16);
    final recSalt = randomBytes(16);
    final recoveryKey = RecoveryKeyCodec.generate();
    final normalizedRec = RecoveryKeyCodec.normalize(recoveryKey);

    final pwKek = await _deriveArgon2Key(
      secretUtf8: utf8.encode(password),
      salt: pwSalt,
      params: kdfParams,
    );
    final recKek = await _deriveArgon2Key(
      secretUtf8: utf8.encode(normalizedRec),
      salt: recSalt,
      params: kdfParams,
    );

    try {
      final pwWrapped = await encryptBytes(
        plaintext: mek,
        key: SecretKey(pwKek),
        aad: utf8.encode(_pwMekAad),
      );
      final recWrapped = await encryptBytes(
        plaintext: mek,
        key: SecretKey(recKek),
        aad: utf8.encode(_recMekAad),
      );

      final now = DateTime.now().toUtc();
      final envelope = KeyEnvelope(
        version: 1,
        vaultId: const Uuid().v4(),
        kdfParams: kdfParams,
        passwordSalt: pwSalt,
        passwordWrappedMek: pwWrapped,
        recoverySalt: recSalt,
        recoveryWrappedMek: recWrapped,
        createdAtUtc: now,
        updatedAtUtc: now,
      );

      final session = await createSessionFromMek(mek);
      return (envelope: envelope, recoveryKey: recoveryKey, session: session);
    } finally {
      pwKek.fillRange(0, pwKek.length, 0);
      recKek.fillRange(0, recKek.length, 0);
      mek.fillRange(0, mek.length, 0);
    }
  }

  /// Unlocks [envelope] using the user's password.
  Future<VaultSession> unlockWithPassword({
    required KeyEnvelope envelope,
    required String password,
  }) async {
    final pwKek = await _deriveArgon2Key(
      secretUtf8: utf8.encode(password),
      salt: envelope.passwordSalt,
      params: envelope.kdfParams,
    );
    try {
      final mek = await decryptBytes(
        payload: envelope.passwordWrappedMek,
        key: SecretKey(pwKek),
        aad: utf8.encode(_pwMekAad),
      );
      try {
        return await createSessionFromMek(mek);
      } finally {
        mek.fillRange(0, mek.length, 0);
      }
    } on SecretBoxAuthenticationError {
      throw const VaultCryptoException('Incorrect password.');
    } finally {
      pwKek.fillRange(0, pwKek.length, 0);
    }
  }

  /// Unlocks [envelope] using the recovery key and re-wraps the MEK under [newPassword].
  Future<({KeyEnvelope updatedEnvelope, VaultSession session})>
  recoverWithRecoveryKey({
    required KeyEnvelope envelope,
    required String recoveryKey,
    required String newPassword,
  }) async {
    if (!RecoveryKeyCodec.isValidFormat(recoveryKey)) {
      throw const VaultCryptoException('Invalid recovery key format.');
    }
    final normalizedRec = RecoveryKeyCodec.normalize(recoveryKey);
    final recKek = await _deriveArgon2Key(
      secretUtf8: utf8.encode(normalizedRec),
      salt: envelope.recoverySalt,
      params: envelope.kdfParams,
    );
    late final Uint8List mek;
    try {
      mek = await decryptBytes(
        payload: envelope.recoveryWrappedMek,
        key: SecretKey(recKek),
        aad: utf8.encode(_recMekAad),
      );
    } on SecretBoxAuthenticationError {
      throw const VaultCryptoException('Recovery key does not match this vault.');
    } finally {
      recKek.fillRange(0, recKek.length, 0);
    }

    try {
      final updated = await _rewrapPassword(envelope: envelope, mek: mek, newPassword: newPassword);
      final session = await createSessionFromMek(mek);
      return (updatedEnvelope: updated, session: session);
    } finally {
      mek.fillRange(0, mek.length, 0);
    }
  }

  /// Unlocks a [remoteEnvelope] downloaded from Google Drive using either the vault's
  /// password or recovery key, optionally wrapping the shared MEK under a device-local password.
  Future<({KeyEnvelope localEnvelope, VaultSession session})> linkRemoteEnvelope({
    required KeyEnvelope remoteEnvelope,
    required String secret,
    required bool isRecoveryKey,
    String? localDevicePassword,
  }) async {
    late final Uint8List mek;
    if (isRecoveryKey) {
      if (!RecoveryKeyCodec.isValidFormat(secret)) {
        throw const VaultCryptoException('Invalid recovery key format.');
      }
      final normalizedRec = RecoveryKeyCodec.normalize(secret);
      final recKek = await _deriveArgon2Key(
        secretUtf8: utf8.encode(normalizedRec),
        salt: remoteEnvelope.recoverySalt,
        params: remoteEnvelope.kdfParams,
      );
      try {
        mek = await decryptBytes(
          payload: remoteEnvelope.recoveryWrappedMek,
          key: SecretKey(recKek),
          aad: utf8.encode(_recMekAad),
        );
      } on SecretBoxAuthenticationError {
        throw const VaultCryptoException('Recovery key does not match this vault.');
      } finally {
        recKek.fillRange(0, recKek.length, 0);
      }
    } else {
      final pwKek = await _deriveArgon2Key(
        secretUtf8: utf8.encode(secret),
        salt: remoteEnvelope.passwordSalt,
        params: remoteEnvelope.kdfParams,
      );
      try {
        mek = await decryptBytes(
          payload: remoteEnvelope.passwordWrappedMek,
          key: SecretKey(pwKek),
          aad: utf8.encode(_pwMekAad),
        );
      } on SecretBoxAuthenticationError {
        throw const VaultCryptoException('Incorrect vault password.');
      } finally {
        pwKek.fillRange(0, pwKek.length, 0);
      }
    }

    try {
      final KeyEnvelope localEnv;
      if (localDevicePassword != null && localDevicePassword.isNotEmpty) {
        final rewrapped = await _rewrapPassword(
          envelope: remoteEnvelope.copyWith(isLocalPasswordOnly: false),
          mek: mek,
          newPassword: localDevicePassword,
        );
        localEnv = rewrapped.copyWith(isLocalPasswordOnly: true);
      } else {
        localEnv = remoteEnvelope.copyWith(isLocalPasswordOnly: false);
      }
      final session = await createSessionFromMek(mek);
      return (localEnvelope: localEnv, session: session);
    } finally {
      mek.fillRange(0, mek.length, 0);
    }
  }

  /// Verifies [currentPassword] and re-wraps MEK under [newPassword] without re-encrypting entries.
  Future<KeyEnvelope> changePassword({
    required KeyEnvelope envelope,
    required String currentPassword,
    required String newPassword,
  }) async {
    final session = await unlockWithPassword(
      envelope: envelope,
      password: currentPassword,
    );
    final mek = session.exportMasterKeyCopy();
    session.dispose();
    try {
      return await _rewrapPassword(
        envelope: envelope,
        mek: mek,
        newPassword: newPassword,
      );
    } finally {
      mek.fillRange(0, mek.length, 0);
    }
  }

  Future<KeyEnvelope> _rewrapPassword({
    required KeyEnvelope envelope,
    required Uint8List mek,
    required String newPassword,
  }) async {
    final newSalt = randomBytes(16);
    final newPwKek = await _deriveArgon2Key(
      secretUtf8: utf8.encode(newPassword),
      salt: newSalt,
      params: kdfParams,
    );
    try {
      final newWrapped = await encryptBytes(
        plaintext: mek,
        key: SecretKey(newPwKek),
        aad: utf8.encode(_pwMekAad),
      );
      return envelope.copyWith(
        kdfParams: kdfParams,
        passwordSalt: newSalt,
        passwordWrappedMek: newWrapped,
        updatedAtUtc: DateTime.now().toUtc(),
      );
    } finally {
      newPwKek.fillRange(0, newPwKek.length, 0);
    }
  }

  /// Derives a distinct subkey for the encrypted SQLite database and constructs a [VaultSession].
  Future<VaultSession> createSessionFromMek(Uint8List mekBytes) async {
    if (mekBytes.length != 32) {
      throw const VaultCryptoException('Invalid master key length.');
    }
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final dbKey = await hkdf.deriveKey(
      secretKey: SecretKey(mekBytes),
      nonce: utf8.encode('memoir-db-salt-v1'),
      info: utf8.encode('memoir-sqlcipher-db-v1'),
    );
    final dbKeyBytes = Uint8List.fromList(await dbKey.extractBytes());
    return VaultSession(
      masterKeyBytes: Uint8List.fromList(mekBytes),
      databaseKeyBytes: dbKeyBytes,
    );
  }

  /// Encrypts arbitrary bytes with AES-256-GCM and a fresh 96-bit random nonce.
  Future<EncryptedPayload> encryptBytes({
    required List<int> plaintext,
    required SecretKey key,
    List<int> aad = const [],
  }) async {
    final nonce = randomBytes(12);
    final box = await _aesGcm.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
      aad: aad,
    );
    return EncryptedPayload(
      nonce: Uint8List.fromList(box.nonce),
      cipherText: Uint8List.fromList(box.cipherText),
      mac: Uint8List.fromList(box.mac.bytes),
    );
  }

  /// Decrypts an AES-256-GCM payload and verifies its authentication tag + AAD.
  Future<Uint8List> decryptBytes({
    required EncryptedPayload payload,
    required SecretKey key,
    List<int> aad = const [],
  }) async {
    final box = SecretBox(
      payload.cipherText,
      nonce: payload.nonce,
      mac: Mac(payload.mac),
    );
    final clear = await _aesGcm.decrypt(
      box,
      secretKey: key,
      aad: aad,
    );
    return Uint8List.fromList(clear);
  }

  Future<EncryptedPayload> encryptJson({
    required Map<String, dynamic> data,
    required SecretKey key,
    String aadContext = '',
  }) {
    return encryptBytes(
      plaintext: utf8.encode(jsonEncode(data)),
      key: key,
      aad: utf8.encode(aadContext),
    );
  }

  Future<Map<String, dynamic>> decryptJson({
    required EncryptedPayload payload,
    required SecretKey key,
    String aadContext = '',
  }) async {
    final bytes = await decryptBytes(
      payload: payload,
      key: key,
      aad: utf8.encode(aadContext),
    );
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  }

  /// Derives a symmetric key using Argon2id inside a background isolate to keep UI responsive.
  static Future<Uint8List> _deriveArgon2Key({
    required List<int> secretUtf8,
    required Uint8List salt,
    required KdfParams params,
  }) {
    final secretCopy = Uint8List.fromList(secretUtf8);
    final saltCopy = Uint8List.fromList(salt);
    final mem = params.memoryKiB;
    final it = params.iterations;
    final par = params.parallelism;
    final len = params.hashLength;

    return Isolate.run(() async {
      final argon2 = Argon2id(
        memory: mem,
        iterations: it,
        parallelism: par,
        hashLength: len,
      );
      final derived = await argon2.deriveKey(
        secretKey: SecretKey(secretCopy),
        nonce: saltCopy,
      );
      secretCopy.fillRange(0, secretCopy.length, 0);
      return Uint8List.fromList(await derived.extractBytes());
    });
  }
}
