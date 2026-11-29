import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/crypto/recovery_key.dart';

void main() {
  group('RecoveryKeyCodec', () {
    test('generates 160-bit Crockford Base32 formatted recovery keys', () {
      final k1 = RecoveryKeyCodec.generate();
      final k2 = RecoveryKeyCodec.generate();
      expect(k1, isNot(equals(k2)));
      expect(k1.split('-').length, 8);
      expect(RecoveryKeyCodec.isValidFormat(k1), isTrue);
      expect(RecoveryKeyCodec.normalize(k1).length, 32);
    });

    test('normalizes lowercase, spaces, hyphens, and ambiguous chars', () {
      const sample = 'abcd-efgh-jkmn-pqrs-tvwx-yz01-2345-6789';
      expect(RecoveryKeyCodec.isValidFormat(sample), isTrue);
      expect(
        RecoveryKeyCodec.normalize('abCd efGh iL0o-pqrs-tvwx-yz01-2345-6789'),
        'ABCDEFGH1100PQRSTVWXYZ0123456789',
      );
    });

    test('rejects short PINs or malformed keys', () {
      expect(RecoveryKeyCodec.isValidFormat('1234'), isFalse);
      expect(RecoveryKeyCodec.isValidFormat('ABCD-EFGH'), isFalse);
    });
  });

  group('CryptoEngine envelope & AEAD security', () {
    final engine = CryptoEngine(kdfParams: KdfParams.fastTest);

    test('creates vault, unlocks with password, and rejects wrong password', () async {
      final created = await engine.createVault(password: 'correct-horse-battery');
      final originalMek = created.session.exportMasterKeyCopy();
      created.session.dispose();

      // Wrong password must fail authentication
      await expectLater(
        engine.unlockWithPassword(
          envelope: created.envelope,
          password: 'wrong-password',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Correct password must unwrap the identical MEK
      final unlocked = await engine.unlockWithPassword(
        envelope: created.envelope,
        password: 'correct-horse-battery',
      );
      expect(unlocked.exportMasterKeyCopy(), equals(originalMek));
      unlocked.dispose();
    });

    test('encrypts and decrypts payloads with AAD binding and detects tampering', () async {
      final created = await engine.createVault(password: 'my-secret-passphrase');
      final session = created.session;

      final payload = await engine.encryptJson(
        data: {'title': 'Quiet evening', 'body': 'Nothing leaked.'},
        key: session.masterKey,
        aadContext: 'memoir:entry:entry-1',
      );

      // Ensure ciphertext never contains plaintext
      final serialized = payload.toJsonString();
      expect(serialized.contains('Quiet evening'), isFalse);
      expect(serialized.contains('Nothing leaked'), isFalse);

      // Valid AAD decrypts cleanly
      final clear = await engine.decryptJson(
        payload: payload,
        key: session.masterKey,
        aadContext: 'memoir:entry:entry-1',
      );
      expect(clear['title'], 'Quiet evening');

      // Wrong AAD fails GCM auth
      await expectLater(
        engine.decryptJson(
          payload: payload,
          key: session.masterKey,
          aadContext: 'memoir:entry:entry-2',
        ),
        throwsA(anything),
      );

      // Tampering with ciphertext fails GCM auth
      final tampered = Uint8List.fromList(payload.cipherText);
      tampered[0] ^= 0xFF;
      await expectLater(
        engine.decryptBytes(
          payload: EncryptedPayload(
            nonce: payload.nonce,
            cipherText: tampered,
            mac: payload.mac,
          ),
          key: session.masterKey,
          aad: utf8.encode('memoir:entry:entry-1'),
        ),
        throwsA(anything),
      );

      session.dispose();
    });

    test('recovery key resets password while preserving MEK and diary access', () async {
      final created = await engine.createVault(password: 'old-password-123');
      final cipherEntry = await engine.encryptJson(
        data: {'text': 'Survives password recovery'},
        key: created.session.masterKey,
        aadContext: 'entry:1',
      );
      created.session.dispose();

      // Wrong recovery key fails
      await expectLater(
        engine.recoverWithRecoveryKey(
          envelope: created.envelope,
          recoveryKey: RecoveryKeyCodec.generate(),
          newPassword: 'new-password-456',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // Valid recovery key succeeds & preserves MEK
      final recovered = await engine.recoverWithRecoveryKey(
        envelope: created.envelope,
        recoveryKey: created.recoveryKey,
        newPassword: 'new-password-456',
      );
      final decrypted = await engine.decryptJson(
        payload: cipherEntry,
        key: recovered.session.masterKey,
        aadContext: 'entry:1',
      );
      expect(decrypted['text'], 'Survives password recovery');
      recovered.session.dispose();

      // Old password no longer works
      await expectLater(
        engine.unlockWithPassword(
          envelope: recovered.updatedEnvelope,
          password: 'old-password-123',
        ),
        throwsA(isA<VaultCryptoException>()),
      );

      // New password works
      final reUnlocked = await engine.unlockWithPassword(
        envelope: recovered.updatedEnvelope,
        password: 'new-password-456',
      );
      expect(reUnlocked.isDisposed, isFalse);
      reUnlocked.dispose();
    });

    test('changePassword re-wraps MEK and keeps recovery key valid', () async {
      final created = await engine.createVault(password: 'first-pass-999');
      final originalDbKey = created.session.databasePragmaHexKey;
      created.session.dispose();

      final updatedEnv = await engine.changePassword(
        envelope: created.envelope,
        currentPassword: 'first-pass-999',
        newPassword: 'second-pass-999',
      );

      final unlocked = await engine.unlockWithPassword(
        envelope: updatedEnv,
        password: 'second-pass-999',
      );
      expect(unlocked.databasePragmaHexKey, equals(originalDbKey));
      unlocked.dispose();

      // Recovery key still works after password change
      final recovered = await engine.recoverWithRecoveryKey(
        envelope: updatedEnv,
        recoveryKey: created.recoveryKey,
        newPassword: 'third-pass-999',
      );
      recovered.session.dispose();
    });

    test('VaultSession wipes key material and throws after dispose', () async {
      final created = await engine.createVault(password: 'wipe-test-pass');
      final session = created.session;
      expect(session.isDisposed, isFalse);
      session.dispose();
      expect(session.isDisposed, isTrue);
      expect(() => session.masterKey, throwsA(isA<VaultCryptoException>()));
      expect(
        () => session.databasePragmaHexKey,
        throwsA(isA<VaultCryptoException>()),
      );
    });
  });
}
