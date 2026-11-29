import 'dart:convert';
import 'dart:typed_data';

import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/goal_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/data/repositories/occasion_repository.dart';
import 'package:memoir/domain/models/attachment.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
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
    this.importedGoals = 0,
    this.importedOccasions = 0,
  });

  final int importedEntries;
  final int skippedEntries;
  final int importedAttachments;
  final int importedGoals;
  final int importedOccasions;
}

/// Exports and restores authenticated, AES-256-GCM encrypted `.memoirbackup` archives.
///
/// Format v1/v2:
/// - `format`: `"memoir-encrypted-backup"`
/// - `version`: `2` (v1 archives remain fully supported)
/// - `exportedAtUtc`: ISO-8601 UTC timestamp
/// - `keyEnvelope`: `KeyEnvelope` JSON (only wrapped keys, salts, KDF params — zero plaintext keys)
/// - `encryptedArchive`: AES-256-GCM encrypted JSON bundle of entries, attachments, goals, and occasions
class BackupService {
  BackupService({
    required this._journalRepo,
    required this._attachmentRepo,
    required this._crypto,
    this._goalRepo,
    this._occasionRepo,
  });

  final JournalRepository _journalRepo;
  final AttachmentRepository _attachmentRepo;
  final CryptoEngine _crypto;
  final GoalRepository? _goalRepo;
  final OccasionRepository? _occasionRepo;

  static const String backupFormatTag = 'memoir-encrypted-backup';
  static const int currentBackupVersion = 2;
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

    final goals = _goalRepo != null
        ? await _goalRepo.getAllGoals(includeDeleted: true)
        : const <GoalItem>[];
    final occasions = _occasionRepo != null
        ? await _occasionRepo.getAllOccasions(includeDeleted: true)
        : const <OccasionItem>[];
    final tombstones = await _journalRepo.getAllTombstones();

    final bundle = {
      'entries': entries.map((e) => e.toSyncJson()).toList(),
      'attachments': serializedAttachments,
      'goals': goals.map((g) => g.toSyncJson()).toList(),
      'occasions': occasions.map((o) => o.toSyncJson()).toList(),
      'tombstones': tombstones
          .map(
            (t) => {
              'entityType': t.entityType,
              'entityId': t.entityId,
              'deletedAtUtc': t.deletedAtUtc.toUtc().toIso8601String(),
            },
          )
          .toList(),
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

    final rawTombstones = (bundle['tombstones'] as List<dynamic>? ?? const []);
    for (final item in rawTombstones.whereType<Map<String, dynamic>>()) {
      final entityType = item['entityType'] as String?;
      final entityId = item['entityId'] as String?;
      final deletedRaw = item['deletedAtUtc'] as String?;
      final deletedAt =
          deletedRaw != null ? DateTime.tryParse(deletedRaw)?.toUtc() : null;
      if (entityType != null && entityId != null && deletedAt != null) {
        await _journalRepo.applyRemoteTombstone(
          entityType: entityType,
          entityId: entityId,
          deletedAtUtc: deletedAt,
        );
      }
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

    var importedGoals = 0;
    if (_goalRepo != null) {
      final rawGoals = (bundle['goals'] as List<dynamic>? ?? const []);
      for (final item in rawGoals.whereType<Map<String, dynamic>>()) {
        final goal = GoalItem.fromSyncJson(
          item,
          syncState: EntrySyncState.pending,
        );
        if (await _goalRepo.importBackupGoal(goal)) {
          importedGoals++;
        }
      }
    }

    var importedOccasions = 0;
    if (_occasionRepo != null) {
      final rawOccasions = (bundle['occasions'] as List<dynamic>? ?? const []);
      for (final item in rawOccasions.whereType<Map<String, dynamic>>()) {
        final occasion = OccasionItem.fromSyncJson(
          item,
          syncState: EntrySyncState.pending,
        );
        if (await _occasionRepo.importBackupOccasion(occasion)) {
          importedOccasions++;
        }
      }
    }

    return BackupRestoreSummary(
      importedEntries: importedEntries,
      skippedEntries: skippedEntries,
      importedAttachments: importedAttachments,
      importedGoals: importedGoals,
      importedOccasions: importedOccasions,
    );
  }
}
