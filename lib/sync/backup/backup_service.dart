import 'dart:convert';
import 'dart:typed_data';

import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/domain/models/attachment.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';

class BackupValidationException implements Exception {
  const BackupValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class BackupRestoreSummary {
  const BackupRestoreSummary({
    required this.importedEntries,
    required this.skippedEntries,
    required this.importedAttachments,
  });

  final int importedEntries;
  final int skippedEntries;
  final int importedAttachments;
}

/// Exports and restores authenticated, AES-256-GCM encrypted `.memoirbackup` archives.
///
/// Format v1:
/// - `format`: `"memoir-encrypted-backup"`
/// - `version`: `1`
/// - `exportedAtUtc`: ISO-8601 UTC timestamp
/// - `keyEnvelope`: `KeyEnvelope` JSON (only wrapped keys, salts, KDF params — zero plaintext keys)
/// - `encryptedArchive`: AES-256-GCM encrypted JSON bundle of all entries and encrypted attachments
class BackupService {
  BackupService({
    required this._journalRepo,
    required this._attachmentRepo,
    required this._crypto,
  });

  final JournalRepository _journalRepo;
  final AttachmentRepository _attachmentRepo;
  final CryptoEngine _crypto;

  static const String backupFormatTag = 'memoir-encrypted-backup';
  static const int currentBackupVersion = 1;
  static const String _aad = 'memoir:backup:archive:v1';

  /// Creates an encrypted backup document containing zero plaintext diary data.
  Future<Uint8List> exportEncryptedBackup({
    required KeyEnvelope envelope,
    required VaultSession session,
  }) async {
    final entries = await _journalRepo.getAllEntries(includeDeleted: true);
    final attachments =
        await _attachmentRepo.getAllAttachments(includeDeleted: true);

    final serializedAttachments = <Map<String, dynamic>>[];
    for (final att in attachments) {
      final blobJson = await _attachmentRepo.readEncryptedPayloadJson(att);
      if (blobJson == null) continue;
      serializedAttachments.add({
        'meta': att.toSyncJson(),
        'blob': jsonDecode(blobJson),
      });
    }

    final bundle = {
      'entries': entries.map((e) => e.toSyncJson()).toList(),
      'attachments': serializedAttachments,
    };

    final encryptedArchive = await _crypto.encryptJson(
      data: bundle,
      key: session.masterKey,
      aadContext: _aad,
    );

    final outerDocument = {
      'format': backupFormatTag,
      'version': currentBackupVersion,
      'exportedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'keyEnvelope': envelope.toJson(),
      'encryptedArchive': encryptedArchive.toJson(),
    };

    return Uint8List.fromList(utf8.encode(jsonEncode(outerDocument)));
  }

  /// Parses the outer envelope from a `.memoirbackup` file without decrypting entries.
  static KeyEnvelope parseBackupEnvelope(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (decoded['format'] != backupFormatTag) {
        throw const BackupValidationException('Not a valid MEMOIR backup file.');
      }
      final version = decoded['version'] as int?;
      if (version == null || version > currentBackupVersion) {
        throw const BackupValidationException(
          'This backup was created by a newer version of MEMOIR.',
        );
      }
      return KeyEnvelope.fromJson(
        decoded['keyEnvelope'] as Map<String, dynamic>,
      );
    } on BackupValidationException {
      rethrow;
    } catch (_) {
      throw const BackupValidationException(
        'Backup file is corrupted or unreadable.',
      );
    }
  }

  /// Validates integrity via AES-256-GCM tag and restores entries without overwriting newer local edits.
  Future<BackupRestoreSummary> restoreEncryptedBackup({
    required Uint8List bytes,
    required VaultSession session,
  }) async {
    final EncryptedPayload payload;
    try {
      final outer = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (outer['format'] != backupFormatTag) {
        throw const BackupValidationException('Invalid MEMOIR backup format.');
      }
      payload = EncryptedPayload.fromJson(
        outer['encryptedArchive'] as Map<String, dynamic>,
      );
    } catch (e) {
      if (e is BackupValidationException) rethrow;
      throw const BackupValidationException('Backup file is corrupted.');
    }

    final Map<String, dynamic> bundle;
    try {
      bundle = await _crypto.decryptJson(
        payload: payload,
        key: session.masterKey,
        aadContext: _aad,
      );
    } catch (_) {
      throw const BackupValidationException(
        'Could not decrypt backup. Ensure you unlocked using the password or recovery key for this backup.',
      );
    }

    var importedEntries = 0;
    var skippedEntries = 0;
    var importedAttachments = 0;

    final rawEntries = (bundle['entries'] as List<dynamic>? ?? const []);
    for (final item in rawEntries) {
      final entry = JournalEntry.fromSyncJson(
        item as Map<String, dynamic>,
        syncState: EntrySyncState.pending,
      );
      final didImport = await _journalRepo.importBackupEntry(entry);
      if (didImport) {
        importedEntries++;
      } else {
        skippedEntries++;
      }
    }

    final rawAtts = (bundle['attachments'] as List<dynamic>? ?? const []);
    for (final item in rawAtts) {
      final map = item as Map<String, dynamic>;
      final meta = map['meta'] as Map<String, dynamic>;
      final id = meta['id'] as String;
      final existing = await _attachmentRepo.getById(id);
      if (existing != null) continue;
      final att = JournalAttachment.fromSyncJson(
        meta,
        localRelativePath: '$id.enc',
        syncState: EntrySyncState.pending,
      );
      await _attachmentRepo.saveEncryptedBlobFromSync(
        attachment: att,
        encryptedPayloadJson: jsonEncode(map['blob']),
      );
      importedAttachments++;
    }

    return BackupRestoreSummary(
      importedEntries: importedEntries,
      skippedEntries: skippedEntries,
      importedAttachments: importedAttachments,
    );
  }
}
