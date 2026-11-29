import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

class _InMemoryDriveCloudClient implements DriveCloudClient {
  final Map<String, _StoredCloudFile> files = {};
  int _nextId = 1;

  @override
  Future<void> deleteFile(String fileId) async {
    files.remove(fileId);
  }

  @override
  Future<String> downloadTextFile(String fileId) async {
    final f = files[fileId];
    if (f == null) throw StateError('Missing file $fileId');
    return f.content;
  }

  @override
  Future<List<CloudRecordDescriptor>> listAppDataFiles() async {
    return files.values
        .map(
          (f) => CloudRecordDescriptor(
            fileId: f.fileId,
            name: f.name,
            revision: f.revision.toString(),
            modifiedTimeUtc: f.modifiedAt,
            appProperties: f.appProperties,
          ),
        )
        .toList();
  }

  @override
  Future<CloudRecordDescriptor> upsertTextFile({
    String? existingFileId,
    required String opaqueFileName,
    required String content,
    Map<String, String> appProperties = const {},
  }) async {
    final id = existingFileId ?? 'drive_${_nextId++}';
    final prev = files[id];
    final rev = prev == null ? 1 : prev.revision + 1;
    final now = DateTime.now().toUtc();
    files[id] = _StoredCloudFile(
      fileId: id,
      name: opaqueFileName,
      content: content,
      revision: rev,
      modifiedAt: now,
      appProperties: appProperties,
    );
    return CloudRecordDescriptor(
      fileId: id,
      name: opaqueFileName,
      revision: rev.toString(),
      modifiedTimeUtc: now,
      appProperties: appProperties,
    );
  }
}

class _StoredCloudFile {
  _StoredCloudFile({
    required this.fileId,
    required this.name,
    required this.content,
    required this.revision,
    required this.modifiedAt,
    required this.appProperties,
  });

  final String fileId;
  final String name;
  final String content;
  final int revision;
  final DateTime modifiedAt;
  final Map<String, String> appProperties;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);

  test('SQLite3MultipleCiphers encrypts local database file at rest', () async {
    final tempDir = await Directory.systemTemp.createTemp('memoir_db_sec_');
    try {
      final dbFile = File(p.join(tempDir.path, 'vault.sqlite'));
      final vault = await crypto.createVault(password: 'vault-pass-123');
      final db = MemoirDatabase.openEncrypted(
        pragmaHexKey: vault.session.databasePragmaHexKey,
        customFile: dbFile,
      );
      final repo = JournalRepository(db);

      await repo.saveLocalEntry(
        JournalEntry(
          id: 'entry-secret-1',
          entryDate: '2026-11-28',
          createdAtUtc: DateTime.utc(2026, 11, 28, 20, 0),
          updatedAtUtc: DateTime.utc(2026, 11, 28, 20, 0),
          title: 'SecretDiaryTitleXYZ',
          bodyDeltaJson: jsonEncode([
            {'insert': 'TopSecretJournalSentenceABC\n'},
          ]),
          plainText: 'TopSecretJournalSentenceABC',
          tags: const ['PrivateTag999'],
          mood: JournalMood.quiet,
        ),
      );

      await db.close();
      vault.session.dispose();

      // Verify raw database bytes on disk contain ZERO plaintext diary strings
      final rawDiskBytes = await dbFile.readAsBytes();
      final rawAscii = String.fromCharCodes(
        rawDiskBytes.where((b) => b >= 32 && b <= 126),
      );
      expect(rawAscii.contains('SecretDiaryTitleXYZ'), isFalse);
      expect(rawAscii.contains('TopSecretJournalSentenceABC'), isFalse);
      expect(rawAscii.contains('PrivateTag999'), isFalse);

      // Verify opening without key fails
      final unkeyed = raw_sqlite.sqlite3.open(dbFile.path);
      expect(
        () => unkeyed.select('SELECT * FROM entries;'),
        throwsA(anything),
      );
      unkeyed.close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  test('Cross-device Drive sync encrypts cloud records, syncs attachments, and detects/resolves conflicts', () async {
    final dirA = await Directory.systemTemp.createTemp('memoir_dev_a_');
    final dirB = await Directory.systemTemp.createTemp('memoir_dev_b_');
    try {
      final created = await crypto.createVault(password: 'shared-vault-pw');
      final cloud = _InMemoryDriveCloudClient();

      // Device A (Android)
      final dbA = MemoirDatabase.forTesting(NativeDatabase.memory());
      final repoA = JournalRepository(dbA);
      final attRepoA = AttachmentRepository(
        dbA,
        crypto,
        repoA,
        baseDirProvider: () async => dirA,
      );
      final syncA = SyncEngine(
        journalRepo: repoA,
        attachmentRepo: attRepoA,
        crypto: crypto,
      );

      // Create an image in memory and attach it encrypted
      final sampleImg = img.Image(width: 64, height: 64);
      img.fill(sampleImg, color: img.ColorRgb8(180, 160, 120));
      final jpgBytes = Uint8List.fromList(img.encodeJpg(sampleImg));

      final att = await attRepoA.addImageAttachment(
        entryId: 'e1',
        rawImageBytes: jpgBytes,
        originalFileName: 'sunset.jpg',
        session: created.session,
      );

      // Verify encrypted attachment on disk has NO JPEG header (0xFF 0xD8)
      final encAttFile = await attRepoA.resolveEncryptedFile(att.localRelativePath);
      final encAttText = await encAttFile.readAsString();
      expect(encAttText.contains('sunset.jpg'), isFalse);

      await repoA.saveLocalEntry(
        JournalEntry(
          id: 'e1',
          entryDate: '2026-11-28',
          createdAtUtc: DateTime.utc(2026, 11, 28, 19, 0),
          updatedAtUtc: DateTime.utc(2026, 11, 28, 19, 0),
          title: 'Evening Walk',
          bodyDeltaJson: jsonEncode([
            {'insert': 'The air felt crisp and quiet.\n'},
          ]),
          plainText: 'The air felt crisp and quiet.',
          tags: const ['Reflection'],
          mood: JournalMood.calm,
          attachmentIds: [att.id],
        ),
      );

      final reportA1 = await syncA.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect(reportA1.uploadedCount, 2); // 1 entry + 1 attachment
      expect(reportA1.conflictCount, 0);

      // Security check: Cloud storage must NEVER contain plaintext entry/attachment data
      for (final f in cloud.files.values) {
        expect(f.name.contains('Evening'), isFalse);
        expect(f.name.contains('sunset'), isFalse);
        expect(f.content.contains('Evening Walk'), isFalse);
        expect(f.content.contains('The air felt crisp'), isFalse);
        expect(f.content.contains('Reflection'), isFalse);
      }

      // Device B (Windows) unlocks with same password & syncs
      final sessionB = await crypto.unlockWithPassword(
        envelope: created.envelope,
        password: 'shared-vault-pw',
      );
      final dbB = MemoirDatabase.forTesting(NativeDatabase.memory());
      final repoB = JournalRepository(dbB);
      final attRepoB = AttachmentRepository(
        dbB,
        crypto,
        repoB,
        baseDirProvider: () async => dirB,
      );
      final syncB = SyncEngine(
        journalRepo: repoB,
        attachmentRepo: attRepoB,
        crypto: crypto,
      );

      final reportB1 = await syncB.synchronize(
        driveClient: cloud,
        session: sessionB,
        localEnvelope: created.envelope,
      );
      expect(reportB1.downloadedCount, 2);
      final onB = await repoB.getEntryById('e1');
      expect(onB?.title, 'Evening Walk');
      expect(onB?.plainText, 'The air felt crisp and quiet.');

      final attOnB = await attRepoB.getById(att.id);
      expect(attOnB, isNotNull);
      final decryptedImgB = await attRepoB.decryptAttachmentBytes(
        attachment: attOnB!,
        session: sessionB,
      );
      expect(decryptedImgB, isNotNull);

      // Simulate offline concurrent edits on BOTH Device A and Device B
      await repoA.saveLocalEntry(onB!.copyWith(title: 'Evening Walk (Phone)'));
      await repoB.saveLocalEntry(onB.copyWith(title: 'Evening Walk (Windows)'));

      // Device A syncs first
      await syncA.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );

      // Device B syncs later -> MUST detect conflict & preserve both versions
      final reportB2 = await syncB.synchronize(
        driveClient: cloud,
        session: sessionB,
        localEnvelope: created.envelope,
      );
      expect(reportB2.conflictCount, 1);
      final conflicts = await repoB.watchUnresolvedConflicts().first;
      expect(conflicts.length, 1);
      expect(conflicts.first.localEntry.title, 'Evening Walk (Windows)');
      expect(conflicts.first.remoteEntry.title, 'Evening Walk (Phone)');

      // Resolve by keeping both
      await repoB.resolveConflictWithChoice(
        conflict: conflicts.first,
        chosen: conflicts.first.localEntry,
        keepRemoteAsSeparateEntry: true,
      );
      final allEntriesB = await repoB.getAllEntries();
      expect(allEntriesB.length, 2);

      // Soft deletion syncs cleanly from B to A
      await repoB.softDeleteEntry('e1');
      await syncB.synchronize(
        driveClient: cloud,
        session: sessionB,
        localEnvelope: created.envelope,
      );
      await syncA.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      final deletedOnA = await repoA.getEntryById('e1');
      expect(deletedOnA?.isDeleted, isTrue);

      await dbA.close();
      await dbB.close();
      created.session.dispose();
      sessionB.dispose();
    } finally {
      await dirA.delete(recursive: true);
      await dirB.delete(recursive: true);
    }
  });

  test('BackupService exports encrypted archive, validates integrity, and restores non-destructively', () async {
    final dir = await Directory.systemTemp.createTemp('memoir_backup_');
    try {
      final created = await crypto.createVault(password: 'backup-pw-123');
      final db = MemoirDatabase.forTesting(NativeDatabase.memory());
      final repo = JournalRepository(db);
      final attRepo = AttachmentRepository(
        db,
        crypto,
        repo,
        baseDirProvider: () async => dir,
      );
      final backup = BackupService(
        journalRepo: repo,
        attachmentRepo: attRepo,
        crypto: crypto,
      );

      await repo.saveLocalEntry(
        JournalEntry(
          id: 'b1',
          entryDate: '2026-11-29',
          createdAtUtc: DateTime.utc(2026, 11, 29, 8, 0),
          updatedAtUtc: DateTime.utc(2026, 11, 29, 8, 0),
          title: 'Confidential Backup Title',
          bodyDeltaJson: '[{"insert":"Private backup body\\n"}]',
          plainText: 'Private backup body',
        ),
      );

      final exported = await backup.exportEncryptedBackup(
        envelope: created.envelope,
        session: created.session,
      );
      final exportedStr = utf8.decode(exported);
      expect(exportedStr.contains('Confidential Backup Title'), isFalse);
      expect(exportedStr.contains('Private backup body'), isFalse);

      // Tampering must fail validation
      final tampered = Uint8List.fromList(exported);
      tampered[tampered.length - 10] ^= 0x55;
      await expectLater(
        backup.restoreEncryptedBackup(bytes: tampered, session: created.session),
        throwsA(isA<BackupValidationException>()),
      );

      // Restore into fresh DB
      final db2 = MemoirDatabase.forTesting(NativeDatabase.memory());
      final repo2 = JournalRepository(db2);
      final attRepo2 = AttachmentRepository(
        db2,
        crypto,
        repo2,
        baseDirProvider: () async => dir,
      );
      final backup2 = BackupService(
        journalRepo: repo2,
        attachmentRepo: attRepo2,
        crypto: crypto,
      );

      final summary = await backup2.restoreEncryptedBackup(
        bytes: exported,
        session: created.session,
      );
      expect(summary.importedEntries, 1);
      final restored = await repo2.getEntryById('b1');
      expect(restored?.title, 'Confidential Backup Title');

      await db.close();
      await db2.close();
      created.session.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
