import 'dart:async';
import 'dart:convert';

import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/domain/models/attachment.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/sync/drive/drive_client.dart';

enum SyncOverallStatus {
  disconnected,
  synced,
  syncing,
  offline,
  pending,
  conflict,
  vaultMismatch,
  failed,
}

class VaultMismatchException implements Exception {
  const VaultMismatchException(this.remoteEnvelope);
  final KeyEnvelope remoteEnvelope;

  @override
  String toString() =>
      'Google Drive already holds an encrypted vault with a different vault ID.';
}

class SyncRunReport {
  const SyncRunReport({
    required this.uploadedCount,
    required this.downloadedCount,
    required this.conflictCount,
    this.errorMessage,
  });

  final int uploadedCount;
  final int downloadedCount;
  final int conflictCount;
  final String? errorMessage;

  bool get succeeded => errorMessage == null;
}

/// Client-side encrypted synchronization engine for Google Drive App Data Folder.
///
/// Zero plaintext titles, bodies, tags, moods, or attachments ever leave the device.
/// Cloud filenames use opaque UUIDs (`entry_<uuid>.enc`, `att_<uuid>.enc`).
class SyncEngine {
  SyncEngine({
    required this._journalRepo,
    required this._attachmentRepo,
    required this._crypto,
  });

  final JournalRepository _journalRepo;
  final AttachmentRepository _attachmentRepo;
  final CryptoEngine _crypto;

  static const String envelopeFileName = 'memoir_vault_envelope_v1.json';

  /// Fetches the encrypted [KeyEnvelope] from Google Drive App Data Folder if present.
  static Future<KeyEnvelope?> fetchRemoteEnvelope(
    DriveCloudClient driveClient,
  ) async {
    final files = await driveClient.listAppDataFiles();
    for (final f in files) {
      if (f.name == envelopeFileName) {
        final raw = await driveClient.downloadTextFile(f.fileId);
        return KeyEnvelope.fromJsonString(raw);
      }
    }
    return null;
  }

  /// Executes a full bidirectional encrypted sync cycle against [driveClient].
  Future<SyncRunReport> synchronize({
    required DriveCloudClient driveClient,
    required VaultSession session,
    required KeyEnvelope localEnvelope,
  }) async {
    var uploaded = 0;
    var downloaded = 0;
    var conflicts = 0;

    final cloudFiles = await driveClient.listAppDataFiles();
    final byName = <String, CloudRecordDescriptor>{
      for (final f in cloudFiles) f.name: f,
    };

    // 1. Ensure encrypted KeyEnvelope metadata exists and matches this vault's vaultId.
    //    Never overwrite a remote vault from a different vaultId or overwrite cloud
    //    password metadata with a device-local password wrapper.
    final remoteEnvFile = byName[envelopeFileName];
    if (remoteEnvFile == null) {
      await driveClient.upsertTextFile(
        opaqueFileName: envelopeFileName,
        content: localEnvelope.copyWith(isLocalPasswordOnly: false).toJsonString(),
        appProperties: {'memoirType': 'envelope'},
      );
    } else {
      final remoteEnv = KeyEnvelope.fromJsonString(
        await driveClient.downloadTextFile(remoteEnvFile.fileId),
      );
      if (remoteEnv.vaultId != localEnvelope.vaultId) {
        throw VaultMismatchException(remoteEnv);
      }
      if (!localEnvelope.isLocalPasswordOnly &&
          localEnvelope.updatedAtUtc.isAfter(remoteEnv.updatedAtUtc)) {
        await driveClient.upsertTextFile(
          existingFileId: remoteEnvFile.fileId,
          opaqueFileName: envelopeFileName,
          content: localEnvelope.toJsonString(),
          appProperties: {'memoirType': 'envelope'},
        );
      }
    }

    // 2. Push pending local queue items (entries & attachments).
    final queue = await _journalRepo.getPendingQueue();
    for (final item in queue) {
      try {
        if (item.entityType == 'entry') {
          final local = await _journalRepo.getEntryById(item.entityId);
          if (local == null) {
            await _journalRepo.removeSyncQueueItem(item.id);
            continue;
          }
          final opaqueName = 'entry_${local.id}.enc';
          final existingRemote = byName[opaqueName];

          // Conflict check before overwriting remote if remote changed since our baseCloudRevision.
          if (existingRemote != null &&
              local.baseCloudRevision != null &&
              existingRemote.revision != local.baseCloudRevision) {
            final remoteEntry = await _downloadAndDecryptEntry(
              driveClient: driveClient,
              descriptor: existingRemote,
              session: session,
            );
            if (_entriesMateriallyDiffer(local, remoteEntry)) {
              await _journalRepo.recordConflict(
                localEntry: local,
                remoteEntry: remoteEntry,
              );
              await _journalRepo.removeSyncQueueItem(item.id);
              conflicts++;
              continue;
            }
          }

          final encryptedPayload = await _crypto.encryptJson(
            data: local.toSyncJson(),
            key: session.masterKey,
            aadContext: 'memoir:entry:${local.id}',
          );
          final savedRemote = await driveClient.upsertTextFile(
            existingFileId: existingRemote?.fileId ?? local.cloudFileId,
            opaqueFileName: opaqueName,
            content: encryptedPayload.toJsonString(),
            appProperties: {
              'memoirType': 'entry',
              'memoirId': local.id,
              'memoirRev': local.revision.toString(),
            },
          );
          byName[opaqueName] = savedRemote;
          await _journalRepo.markEntrySynced(
            entryId: local.id,
            cloudFileId: savedRemote.fileId,
            cloudRevision: savedRemote.revision,
          );
          await _journalRepo.removeSyncQueueItem(item.id);
          uploaded++;
        } else if (item.entityType == 'attachment') {
          final att = await _attachmentRepo.getById(item.entityId);
          if (att == null) {
            await _journalRepo.removeSyncQueueItem(item.id);
            continue;
          }
          final opaqueName = 'att_${att.id}.enc';
          final existingRemote = byName[opaqueName];
          if (att.isDeleted) {
            if (existingRemote != null) {
              await driveClient.deleteFile(existingRemote.fileId);
              byName.remove(opaqueName);
            }
            await _journalRepo.removeSyncQueueItem(item.id);
            uploaded++;
          } else {
            final encryptedBlobJson =
                await _attachmentRepo.readEncryptedPayloadJson(att);
            if (encryptedBlobJson == null) {
              await _journalRepo.removeSyncQueueItem(item.id);
              continue;
            }
            final envelopeMeta = await _crypto.encryptJson(
              data: att.toSyncJson(),
              key: session.masterKey,
              aadContext: 'memoir:attachment-meta:${att.id}',
            );
            final combined = jsonEncode({
              'meta': envelopeMeta.toJson(),
              'blob': jsonDecode(encryptedBlobJson),
            });
            final savedRemote = await driveClient.upsertTextFile(
              existingFileId: existingRemote?.fileId ?? att.cloudFileId,
              opaqueFileName: opaqueName,
              content: combined,
              appProperties: {
                'memoirType': 'attachment',
                'memoirId': att.id,
              },
            );
            await _attachmentRepo.markAttachmentSynced(att.id, savedRemote.fileId);
            await _journalRepo.removeSyncQueueItem(item.id);
            uploaded++;
          }
        }
      } catch (e) {
        await _journalRepo.recordSyncQueueFailure(
          item.id,
          e.toString(),
          item.attempts,
        );
        if (item.entityType == 'entry') {
          await _journalRepo.markEntrySyncFailed(item.entityId);
        }
      }
    }

    // 3. Pull remote entries we don't have or whose cloud revision advanced.
    for (final descriptor in byName.values) {
      if (!descriptor.name.startsWith('entry_') ||
          !descriptor.name.endsWith('.enc')) {
        continue;
      }
      final entryId = descriptor.name.substring(
        'entry_'.length,
        descriptor.name.length - '.enc'.length,
      );
      final local = await _journalRepo.getEntryById(entryId);
      if (local != null &&
          local.baseCloudRevision == descriptor.revision &&
          local.syncState == EntrySyncState.synced) {
        continue;
      }

      final remoteEntry = await _downloadAndDecryptEntry(
        driveClient: driveClient,
        descriptor: descriptor,
        session: session,
      );

      if (local == null) {
        await _journalRepo.applySyncedRemoteEntry(remoteEntry);
        downloaded++;
      } else if (local.syncState == EntrySyncState.pending) {
        if (_entriesMateriallyDiffer(local, remoteEntry)) {
          await _journalRepo.recordConflict(
            localEntry: local,
            remoteEntry: remoteEntry,
          );
          conflicts++;
        }
      } else if (local.syncState != EntrySyncState.conflict &&
          local.baseCloudRevision != descriptor.revision) {
        await _journalRepo.applySyncedRemoteEntry(remoteEntry);
        downloaded++;
      }
    }

    // 4. Pull missing encrypted attachments.
    for (final descriptor in byName.values) {
      if (!descriptor.name.startsWith('att_') ||
          !descriptor.name.endsWith('.enc')) {
        continue;
      }
      final attId = descriptor.name.substring(
        'att_'.length,
        descriptor.name.length - '.enc'.length,
      );
      final existingAtt = await _attachmentRepo.getById(attId);
      if (existingAtt != null) continue;

      final raw = await driveClient.downloadTextFile(descriptor.fileId);
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final metaPayload = EncryptedPayload.fromJson(
        decoded['meta'] as Map<String, dynamic>,
      );
      final metaJson = await _crypto.decryptJson(
        payload: metaPayload,
        key: session.masterKey,
        aadContext: 'memoir:attachment-meta:$attId',
      );
      final att = JournalAttachment.fromSyncJson(
        metaJson,
        localRelativePath: '$attId.enc',
        cloudFileId: descriptor.fileId,
        syncState: EntrySyncState.synced,
      );
      await _attachmentRepo.saveEncryptedBlobFromSync(
        attachment: att,
        encryptedPayloadJson: jsonEncode(decoded['blob']),
      );
      downloaded++;
    }

    return SyncRunReport(
      uploadedCount: uploaded,
      downloadedCount: downloaded,
      conflictCount: conflicts,
    );
  }

  Future<JournalEntry> _downloadAndDecryptEntry({
    required DriveCloudClient driveClient,
    required CloudRecordDescriptor descriptor,
    required VaultSession session,
  }) async {
    final raw = await driveClient.downloadTextFile(descriptor.fileId);
    final payload = EncryptedPayload.fromJsonString(raw);
    final entryId = descriptor.name.substring(
      'entry_'.length,
      descriptor.name.length - '.enc'.length,
    );
    final json = await _crypto.decryptJson(
      payload: payload,
      key: session.masterKey,
      aadContext: 'memoir:entry:$entryId',
    );
    return JournalEntry.fromSyncJson(
      json,
      cloudFileId: descriptor.fileId,
      cloudRevision: descriptor.revision,
      syncState: EntrySyncState.synced,
    );
  }

  bool _entriesMateriallyDiffer(JournalEntry a, JournalEntry b) {
    return (a.title ?? '') != (b.title ?? '') ||
        a.bodyDeltaJson != b.bodyDeltaJson ||
        a.isDeleted != b.isDeleted ||
        a.mood != b.mood ||
        jsonEncode(a.tags) != jsonEncode(b.tags);
  }
}
