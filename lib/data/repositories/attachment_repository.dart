import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:image/image.dart' as img;
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/domain/models/attachment.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Stores, compresses, encrypts, and decrypts image attachments locally using AES-256-GCM.
class AttachmentRepository {
  AttachmentRepository(
    this._db,
    this._crypto,
    this._journalRepo, {
    Future<Directory> Function()? baseDirProvider,
  }) : _baseDirProvider = baseDirProvider ?? getApplicationSupportDirectory;

  final MemoirDatabase _db;
  final CryptoEngine _crypto;
  final JournalRepository _journalRepo;
  final Future<Directory> Function() _baseDirProvider;

  static const _uuid = Uuid();
  static const int maxImageDimension = 1800;

  Future<Directory> _attachmentsDir() async {
    final base = await _baseDirProvider();
    final dir = Directory(p.join(base.path, 'encrypted_attachments'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> resolveEncryptedFile(String relativePath) async {
    final dir = await _attachmentsDir();
    return File(p.join(dir.path, relativePath));
  }

  Future<List<JournalAttachment>> getAttachmentsForEntry(String entryId) async {
    final rows = await (_db.select(_db.attachments)
          ..where((t) => t.entryId.equals(entryId) & t.isDeleted.equals(false))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAtUtc)]))
        .get();
    return rows.map(_map).toList();
  }

  Future<List<JournalAttachment>> getAllAttachments({
    bool includeDeleted = false,
  }) async {
    final q = _db.select(_db.attachments);
    if (!includeDeleted) {
      q.where((t) => t.isDeleted.equals(false));
    }
    final rows = await q.get();
    return rows.map(_map).toList();
  }

  Future<JournalAttachment?> getById(String id) async {
    final row = await (_db.select(_db.attachments)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _map(row);
  }

  /// Compresses an image in memory, encrypts it with AES-256-GCM, and saves only ciphertext to disk.
  Future<JournalAttachment> addImageAttachment({
    required String entryId,
    required Uint8List rawImageBytes,
    required String originalFileName,
    required VaultSession session,
  }) async {
    final decoded = img.decodeImage(rawImageBytes);
    if (decoded == null) {
      throw const FormatException('Unsupported or corrupted image file.');
    }

    final resized = (decoded.width > maxImageDimension ||
            decoded.height > maxImageDimension)
        ? img.copyResize(
            decoded,
            width: decoded.width >= decoded.height ? maxImageDimension : null,
            height: decoded.height > decoded.width ? maxImageDimension : null,
            interpolation: img.Interpolation.average,
          )
        : decoded;

    final compressedBytes = Uint8List.fromList(
      img.encodeJpg(resized, quality: 85),
    );
    final id = _uuid.v4();
    final relPath = '$id.enc';
    final payload = await _crypto.encryptBytes(
      plaintext: compressedBytes,
      key: session.masterKey,
      aad: utf8.encode('memoir:attachment:$id'),
    );

    final file = await resolveEncryptedFile(relPath);
    await file.writeAsString(payload.toJsonString(), flush: true);

    final attachment = JournalAttachment(
      id: id,
      entryId: entryId,
      fileName: p.setExtension(p.basename(originalFileName), '.jpg'),
      mimeType: 'image/jpeg',
      byteSize: compressedBytes.length,
      width: resized.width,
      height: resized.height,
      localRelativePath: relPath,
      syncState: EntrySyncState.pending,
      createdAtUtc: DateTime.now().toUtc(),
    );

    await _db.into(_db.attachments).insert(
      AttachmentsCompanion.insert(
        id: attachment.id,
        entryId: attachment.entryId,
        fileName: attachment.fileName,
        mimeType: attachment.mimeType,
        byteSize: attachment.byteSize,
        width: attachment.width,
        height: attachment.height,
        localRelativePath: attachment.localRelativePath,
        syncState: const Value('pending'),
        createdAtUtc: attachment.createdAtUtc,
      ),
    );
    await _journalRepo.enqueueSync(
      entityType: 'attachment',
      entityId: attachment.id,
      operation: 'upsert',
    );
    return attachment;
  }

  /// Reads encrypted blob from disk and decrypts image bytes in memory only.
  Future<Uint8List?> decryptAttachmentBytes({
    required JournalAttachment attachment,
    required VaultSession session,
  }) async {
    final file = await resolveEncryptedFile(attachment.localRelativePath);
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    final payload = EncryptedPayload.fromJsonString(raw);
    return _crypto.decryptBytes(
      payload: payload,
      key: session.masterKey,
      aad: utf8.encode('memoir:attachment:${attachment.id}'),
    );
  }

  /// Writes an encrypted attachment blob received from sync or backup directly without plaintext intermediate files.
  Future<void> saveEncryptedBlobFromSync({
    required JournalAttachment attachment,
    required String encryptedPayloadJson,
  }) async {
    final file = await resolveEncryptedFile(attachment.localRelativePath);
    await file.writeAsString(encryptedPayloadJson, flush: true);
    await _db.into(_db.attachments).insertOnConflictUpdate(
      AttachmentsCompanion(
        id: Value(attachment.id),
        entryId: Value(attachment.entryId),
        fileName: Value(attachment.fileName),
        mimeType: Value(attachment.mimeType),
        byteSize: Value(attachment.byteSize),
        width: Value(attachment.width),
        height: Value(attachment.height),
        localRelativePath: Value(attachment.localRelativePath),
        cloudFileId: Value(attachment.cloudFileId),
        syncState: Value(attachment.syncState.name),
        isDeleted: Value(attachment.isDeleted),
        createdAtUtc: Value(attachment.createdAtUtc.toUtc()),
      ),
    );
  }

  Future<String?> readEncryptedPayloadJson(JournalAttachment attachment) async {
    final file = await resolveEncryptedFile(attachment.localRelativePath);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<void> markAttachmentSynced(String id, String cloudFileId) async {
    await (_db.update(_db.attachments)..where((t) => t.id.equals(id))).write(
      AttachmentsCompanion(
        cloudFileId: Value(cloudFileId),
        syncState: const Value('synced'),
      ),
    );
  }

  Future<void> softDeleteAttachment(String id) async {
    final existing = await getById(id);
    if (existing == null) return;
    await (_db.update(_db.attachments)..where((t) => t.id.equals(id))).write(
      const AttachmentsCompanion(
        isDeleted: Value(true),
        syncState: Value('pending'),
      ),
    );
    await _journalRepo.enqueueSync(
      entityType: 'attachment',
      entityId: id,
      operation: 'delete',
    );
  }

  JournalAttachment _map(Attachment row) {
    return JournalAttachment(
      id: row.id,
      entryId: row.entryId,
      fileName: row.fileName,
      mimeType: row.mimeType,
      byteSize: row.byteSize,
      width: row.width,
      height: row.height,
      localRelativePath: row.localRelativePath,
      cloudFileId: row.cloudFileId,
      syncState: EntrySyncState.values.firstWhere(
        (s) => s.name == row.syncState,
        orElse: () => EntrySyncState.pending,
      ),
      isDeleted: row.isDeleted,
      createdAtUtc: row.createdAtUtc.toUtc(),
    );
  }
}
