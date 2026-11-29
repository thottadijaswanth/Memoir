import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:memoir/data/database/memoir_database.dart' hide SyncConflict;
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/sync_conflict.dart';
import 'package:uuid/uuid.dart';

/// Encrypted local repository for journal entries, local search, conflicts, and sync queue.
class JournalRepository {
  JournalRepository(this._db);

  final MemoirDatabase _db;
  static const _uuid = Uuid();

  Stream<List<JournalEntry>> watchActiveEntries() {
    final query = (_db.select(_db.entries)
          ..where((t) => t.isDeleted.equals(false))
          ..orderBy([
            (t) => OrderingTerm.desc(t.entryDate),
            (t) => OrderingTerm.desc(t.createdAtUtc),
          ]));
    return query.watch().map((rows) => rows.map(_mapEntry).toList());
  }

  Stream<List<JournalEntry>> watchDeletedEntries() {
    final query = (_db.select(_db.entries)
          ..where((t) => t.isDeleted.equals(true))
          ..orderBy([(t) => OrderingTerm.desc(t.deletedAtUtc)]));
    return query.watch().map((rows) => rows.map(_mapEntry).toList());
  }

  Future<List<JournalEntry>> getAllEntries({bool includeDeleted = false}) async {
    final query = _db.select(_db.entries);
    if (!includeDeleted) {
      query.where((t) => t.isDeleted.equals(false));
    }
    query.orderBy([
      (t) => OrderingTerm.desc(t.entryDate),
      (t) => OrderingTerm.desc(t.createdAtUtc),
    ]);
    final rows = await query.get();
    return rows.map(_mapEntry).toList();
  }

  Future<JournalEntry?> getEntryById(String id) async {
    final row = await (_db.select(_db.entries)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapEntry(row);
  }

  Future<List<JournalEntry>> getEntriesForDate(String entryDate) async {
    final rows = await (_db.select(_db.entries)
          ..where(
            (t) => t.entryDate.equals(entryDate) & t.isDeleted.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAtUtc)]))
        .get();
    return rows.map(_mapEntry).toList();
  }

  Future<Map<String, int>> getMonthEntryCounts(int year, int month) async {
    final prefix = '$year-${month.toString().padLeft(2, '0')}-';
    final rows = await (_db.select(_db.entries)
          ..where(
            (t) => t.entryDate.like('$prefix%') & t.isDeleted.equals(false),
          ))
        .get();
    final counts = <String, int>{};
    for (final row in rows) {
      counts[row.entryDate] = (counts[row.entryDate] ?? 0) + 1;
    }
    return counts;
  }

  Future<List<JournalEntry>> getOnThisDayEntries({
    required int month,
    required int day,
    required int currentYear,
  }) async {
    final suffix =
        '-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    final rows = await (_db.select(_db.entries)
          ..where(
            (t) => t.entryDate.like('%$suffix') & t.isDeleted.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.entryDate)]))
        .get();
    return rows
        .map(_mapEntry)
        .where((e) => !e.entryDate.startsWith('$currentYear-'))
        .toList();
  }

  Future<List<JournalEntry>> searchEntries({
    String query = '',
    String? tag,
    String? fromDate,
    String? toDate,
  }) async {
    final all = await getAllEntries();
    final q = query.trim().toLowerCase();
    final t = tag?.trim().toLowerCase();

    return all.where((entry) {
      if (fromDate != null && entry.entryDate.compareTo(fromDate) < 0) {
        return false;
      }
      if (toDate != null && entry.entryDate.compareTo(toDate) > 0) {
        return false;
      }
      if (t != null &&
          t.isNotEmpty &&
          !entry.tags.any((item) => item.toLowerCase() == t)) {
        return false;
      }
      if (q.isEmpty) return true;
      final inTitle = (entry.title ?? '').toLowerCase().contains(q);
      final inBody = entry.plainText.toLowerCase().contains(q);
      final inTags = entry.tags.any((item) => item.toLowerCase().contains(q));
      return inTitle || inBody || inTags;
    }).toList();
  }

  Future<List<String>> getAllTags() async {
    final entries = await getAllEntries();
    final tags = <String>{};
    for (final e in entries) {
      tags.addAll(e.tags);
    }
    final sorted = tags.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

  /// Saves a local edit and marks it pending for encrypted synchronization.
  Future<JournalEntry> saveLocalEntry(JournalEntry entry) async {
    final existing = await getEntryById(entry.id);
    final now = DateTime.now().toUtc();
    final nextRevision = existing == null ? entry.revision : existing.revision + 1;
    final updated = entry.copyWith(
      updatedAtUtc: now,
      revision: nextRevision,
      syncState: existing?.syncState == EntrySyncState.conflict
          ? EntrySyncState.conflict
          : EntrySyncState.pending,
    );

    await _db.transaction(() async {
      await _db.into(_db.entries).insertOnConflictUpdate(_toCompanion(updated));
      await _enqueueSyncLocked(
        entityType: 'entry',
        entityId: updated.id,
        operation: updated.isDeleted ? 'delete' : 'upsert',
      );
    });
    return updated;
  }

  Future<void> softDeleteEntry(String id) async {
    final existing = await getEntryById(id);
    if (existing == null) return;
    if (existing.isDeleted) {
      // Idempotent guard: never create duplicates or re-bump already-deleted rows.
      if (existing.syncState != EntrySyncState.synced) {
        await _enqueueSyncLocked(
          entityType: 'entry',
          entityId: id,
          operation: 'delete',
        );
      }
      return;
    }
    final now = DateTime.now().toUtc();
    final deleted = existing.copyWith(
      isDeleted: true,
      deletedAtUtc: now,
      updatedAtUtc: now,
      revision: existing.revision + 1,
      syncState: EntrySyncState.pending,
    );
    await _db.transaction(() async {
      await _db.into(_db.entries).insertOnConflictUpdate(_toCompanion(deleted));
      await (_db.delete(_db.syncConflicts)
            ..where((t) => t.entryId.equals(id)))
          .go();
      await _enqueueSyncLocked(
        entityType: 'entry',
        entityId: id,
        operation: 'delete',
      );
    });
  }

  Future<void> restoreDeletedEntry(String id) async {
    final existing = await getEntryById(id);
    if (existing == null || !existing.isDeleted) return;
    final now = DateTime.now().toUtc();
    final restored = existing.copyWith(
      isDeleted: false,
      clearDeletedAt: true,
      updatedAtUtc: now,
      revision: existing.revision + 1,
      syncState: EntrySyncState.pending,
    );
    await _db.transaction(() async {
      await (_db.delete(_db.deletionTombstones)
            ..where((t) => t.id.equals('entry:$id')))
          .go();
      await (_db.delete(_db.syncConflicts)
            ..where((t) => t.entryId.equals(id)))
          .go();
      await _db.into(_db.entries).insertOnConflictUpdate(_toCompanion(restored));
      await _enqueueSyncLocked(
        entityType: 'entry',
        entityId: id,
        operation: 'upsert',
      );
    });
  }

  Future<void> permanentlyDeleteEntry(String id) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await _permanentlyDeleteEntryInTx(id, now);
    });
  }

  Future<int> emptyTrash() async {
    final trashed = await (_db.select(_db.entries)
          ..where((t) => t.isDeleted.equals(true)))
        .get();
    if (trashed.isEmpty) return 0;
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      for (final row in trashed) {
        await _permanentlyDeleteEntryInTx(row.id, now);
      }
    });
    return trashed.length;
  }

  Future<void> _permanentlyDeleteEntryInTx(String id, DateTime deletedAtUtc) async {
    // Mark attachments deleted and enqueue their remote cleanup before removing entry row.
    final entryAtts = await (_db.select(_db.attachments)
          ..where((t) => t.entryId.equals(id)))
        .get();
    for (final att in entryAtts) {
      if (!att.isDeleted) {
        await (_db.update(_db.attachments)..where((t) => t.id.equals(att.id)))
            .write(const AttachmentsCompanion(isDeleted: Value(true)));
      }
      await _enqueueSyncLocked(
        entityType: 'attachment',
        entityId: att.id,
        operation: 'delete',
      );
    }

    await (_db.delete(_db.entries)..where((t) => t.id.equals(id))).go();
    await (_db.delete(_db.syncConflicts)..where((t) => t.entryId.equals(id)))
        .go();
    // Remove any stale 'entry' queue item so a permanently deleted entry is never uploaded.
    await (_db.delete(_db.syncQueueItems)
          ..where(
            (t) => t.entityType.equals('entry') & t.entityId.equals(id),
          ))
        .go();

    await _db.into(_db.deletionTombstones).insertOnConflictUpdate(
      DeletionTombstonesCompanion(
        id: Value('entry:$id'),
        entityType: const Value('entry'),
        entityId: Value(id),
        deletedAtUtc: Value(deletedAtUtc.toUtc()),
        syncedToCloud: const Value(false),
      ),
    );
    await _enqueueSyncLocked(
      entityType: 'entry_tombstone',
      entityId: id,
      operation: 'delete',
    );
  }

  Future<DeletionTombstone?> getTombstone(
    String entityType,
    String entityId,
  ) async {
    return (_db.select(_db.deletionTombstones)
          ..where((t) => t.id.equals('$entityType:$entityId')))
        .getSingleOrNull();
  }

  Future<List<DeletionTombstone>> getAllTombstones() {
    return _db.select(_db.deletionTombstones).get();
  }

  Future<void> markTombstoneSynced({
    required String entityType,
    required String entityId,
    required String cloudFileId,
  }) async {
    await (_db.update(_db.deletionTombstones)
          ..where((t) => t.id.equals('$entityType:$entityId')))
        .write(
      DeletionTombstonesCompanion(
        cloudFileId: Value(cloudFileId),
        syncedToCloud: const Value(true),
      ),
    );
  }

  /// Applies a verified remote permanent-deletion tombstone without resurrecting records.
  Future<bool> applyRemoteTombstone({
    required String entityType,
    required String entityId,
    required DateTime deletedAtUtc,
    String? cloudFileId,
  }) async {
    final normalizedDeleted = deletedAtUtc.toUtc();
    return _db.transaction(() async {
      final existingTomb = await getTombstone(entityType, entityId);
      if (existingTomb != null &&
          existingTomb.deletedAtUtc.toUtc().isAfter(normalizedDeleted)) {
        return false;
      }

      var changed = false;
      if (entityType == 'entry') {
        final local = await getEntryById(entityId);
        if (local != null && !local.updatedAtUtc.isAfter(normalizedDeleted)) {
          final entryAtts = await (_db.select(_db.attachments)
                ..where((t) => t.entryId.equals(entityId)))
              .get();
          for (final att in entryAtts) {
            await (_db.update(_db.attachments)
                  ..where((t) => t.id.equals(att.id)))
                .write(const AttachmentsCompanion(isDeleted: Value(true)));
          }
          await (_db.delete(_db.entries)
                ..where((t) => t.id.equals(entityId)))
              .go();
          await (_db.delete(_db.syncConflicts)
                ..where((t) => t.entryId.equals(entityId)))
              .go();
          await (_db.delete(_db.syncQueueItems)
                ..where(
                  (t) =>
                      t.entityType.equals('entry') & t.entityId.equals(entityId),
                ))
              .go();
          changed = true;
        }
      }

      await _db.into(_db.deletionTombstones).insertOnConflictUpdate(
        DeletionTombstonesCompanion(
          id: Value('$entityType:$entityId'),
          entityType: Value(entityType),
          entityId: Value(entityId),
          deletedAtUtc: Value(normalizedDeleted),
          cloudFileId: Value(cloudFileId),
          syncedToCloud: Value(cloudFileId != null),
        ),
      );
      return changed;
    });
  }

  Future<void> applySyncedRemoteEntry(JournalEntry remote) async {
    final tomb = await getTombstone('entry', remote.id);
    if (tomb != null &&
        !remote.updatedAtUtc.toUtc().isAfter(tomb.deletedAtUtc.toUtc())) {
      return;
    }
    final local = await getEntryById(remote.id);
    if (local != null &&
        local.isDeleted &&
        local.updatedAtUtc.isAfter(remote.updatedAtUtc)) {
      return;
    }
    await _db.into(_db.entries).insertOnConflictUpdate(
      _toCompanion(remote.copyWith(syncState: EntrySyncState.synced)),
    );
  }

  /// Imports an entry from a backup without destroying newer local data or resurrecting tombstones.
  Future<bool> importBackupEntry(JournalEntry imported) async {
    final tomb = await getTombstone('entry', imported.id);
    if (tomb != null &&
        !imported.updatedAtUtc.toUtc().isAfter(tomb.deletedAtUtc.toUtc())) {
      return false;
    }
    final existing = await getEntryById(imported.id);
    if (existing != null) {
      if (existing.updatedAtUtc.isAfter(imported.updatedAtUtc) ||
          existing.updatedAtUtc.isAtSameMomentAs(imported.updatedAtUtc)) {
        return false; // Preserve existing newer/identical entry
      }
    }
    await _db.into(_db.entries).insertOnConflictUpdate(
      _toCompanion(imported.copyWith(syncState: EntrySyncState.pending)),
    );
    await _enqueueSyncLocked(
      entityType: 'entry',
      entityId: imported.id,
      operation: imported.isDeleted ? 'delete' : 'upsert',
    );
    return true;
  }

  Future<void> markEntrySynced({
    required String entryId,
    required String cloudFileId,
    required String cloudRevision,
  }) async {
    await (_db.update(_db.entries)..where((t) => t.id.equals(entryId))).write(
      EntriesCompanion(
        cloudFileId: Value(cloudFileId),
        baseCloudRevision: Value(cloudRevision),
        syncState: const Value('synced'),
      ),
    );
  }

  Future<void> markEntrySyncFailed(String entryId) async {
    await (_db.update(_db.entries)..where((t) => t.id.equals(entryId))).write(
      const EntriesCompanion(syncState: Value('failed')),
    );
  }

  Future<List<SyncQueueItem>> getPendingQueue() {
    final now = DateTime.now().toUtc();
    return (_db.select(_db.syncQueueItems)
          ..where(
            (t) =>
                t.nextRetryAtUtc.isNull() |
                t.nextRetryAtUtc.isSmallerOrEqualValue(now),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAtUtc)]))
        .get();
  }

  Future<int> getPendingQueueCount() async {
    final rows = await _db.select(_db.syncQueueItems).get();
    return rows.length;
  }

  Future<void> enqueueSync({
    required String entityType,
    required String entityId,
    required String operation,
  }) => _enqueueSyncLocked(
    entityType: entityType,
    entityId: entityId,
    operation: operation,
  );

  Future<void> _enqueueSyncLocked({
    required String entityType,
    required String entityId,
    required String operation,
  }) async {
    final existing = await (_db.select(_db.syncQueueItems)
          ..where(
            (t) =>
                t.entityType.equals(entityType) & t.entityId.equals(entityId),
          ))
        .getSingleOrNull();
    final now = DateTime.now().toUtc();
    if (existing != null) {
      await (_db.update(_db.syncQueueItems)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        SyncQueueItemsCompanion(
          operation: Value(operation),
          nextRetryAtUtc: const Value(null),
        ),
      );
    } else {
      await _db.into(_db.syncQueueItems).insert(
        SyncQueueItemsCompanion.insert(
          id: _uuid.v4(),
          entityType: entityType,
          entityId: entityId,
          operation: operation,
          createdAtUtc: now,
        ),
      );
    }
  }

  Future<void> removeSyncQueueItem(String id) async {
    await (_db.delete(_db.syncQueueItems)..where((t) => t.id.equals(id))).go();
  }

  Future<void> recordSyncQueueFailure(String id, String error, int attempts) async {
    final backoffSeconds = (1 << attempts.clamp(0, 8)) * 5;
    final nextRetry = DateTime.now().toUtc().add(
      Duration(seconds: backoffSeconds),
    );
    await (_db.update(_db.syncQueueItems)..where((t) => t.id.equals(id))).write(
      SyncQueueItemsCompanion(
        attempts: Value(attempts + 1),
        lastError: Value(error),
        nextRetryAtUtc: Value(nextRetry),
      ),
    );
  }

  // Conflicts
  Stream<List<SyncConflict>> watchUnresolvedConflicts() {
    return (_db.select(_db.syncConflicts)
          ..where((t) => t.resolved.equals(false))
          ..orderBy([(t) => OrderingTerm.desc(t.detectedAtUtc)]))
        .watch()
        .map(
          (rows) => rows
              .map(
                (r) => SyncConflict(
                  id: r.id,
                  entryId: r.entryId,
                  localEntry: JournalEntry.fromJsonString(r.localSnapshotJson),
                  remoteEntry: JournalEntry.fromJsonString(r.remoteSnapshotJson),
                  detectedAtUtc: r.detectedAtUtc,
                  resolved: r.resolved,
                ),
              )
              .toList(),
        );
  }

  Future<void> recordConflict({
    required JournalEntry localEntry,
    required JournalEntry remoteEntry,
  }) async {
    await _db.transaction(() async {
      await (_db.update(_db.entries)
            ..where((t) => t.id.equals(localEntry.id)))
          .write(const EntriesCompanion(syncState: Value('conflict')));
      await _db.into(_db.syncConflicts).insert(
        SyncConflictsCompanion.insert(
          id: _uuid.v4(),
          entryId: localEntry.id,
          localSnapshotJson: localEntry.toJsonString(),
          remoteSnapshotJson: remoteEntry.toJsonString(),
          detectedAtUtc: DateTime.now().toUtc(),
        ),
      );
    });
  }

  Future<void> resolveConflictWithChoice({
    required SyncConflict conflict,
    required JournalEntry chosen,
    bool keepRemoteAsSeparateEntry = false,
  }) async {
    await _db.transaction(() async {
      final now = DateTime.now().toUtc();
      final updated = chosen.copyWith(
        updatedAtUtc: now,
        revision: (conflict.localEntry.revision > conflict.remoteEntry.revision
                ? conflict.localEntry.revision
                : conflict.remoteEntry.revision) +
            1,
        baseCloudRevision: conflict.remoteEntry.baseCloudRevision,
        cloudFileId:
            conflict.remoteEntry.cloudFileId ?? conflict.localEntry.cloudFileId,
        syncState: EntrySyncState.pending,
      );
      await _db.into(_db.entries).insertOnConflictUpdate(_toCompanion(updated));
      await _enqueueSyncLocked(
        entityType: 'entry',
        entityId: updated.id,
        operation: updated.isDeleted ? 'delete' : 'upsert',
      );

      if (keepRemoteAsSeparateEntry) {
        final copyId = _uuid.v4();
        final copyEntry = JournalEntry(
          id: copyId,
          entryDate: conflict.remoteEntry.entryDate,
          createdAtUtc: conflict.remoteEntry.createdAtUtc,
          updatedAtUtc: now,
          title: conflict.remoteEntry.title != null
              ? '${conflict.remoteEntry.title} (Synced copy)'
              : 'Synced copy',
          bodyDeltaJson: conflict.remoteEntry.bodyDeltaJson,
          plainText: conflict.remoteEntry.plainText,
          tags: conflict.remoteEntry.tags,
          mood: conflict.remoteEntry.mood,
          templateId: conflict.remoteEntry.templateId,
          revision: 1,
          syncState: EntrySyncState.pending,
          attachmentIds: conflict.remoteEntry.attachmentIds,
          linkedGoalIds: conflict.remoteEntry.linkedGoalIds,
          linkedOccasionIds: conflict.remoteEntry.linkedOccasionIds,
        );
        await _db.into(_db.entries).insert(_toCompanion(copyEntry));
        await _enqueueSyncLocked(
          entityType: 'entry',
          entityId: copyId,
          operation: 'upsert',
        );
      }

      await (_db.update(_db.syncConflicts)
            ..where((t) => t.id.equals(conflict.id)))
          .write(const SyncConflictsCompanion(resolved: Value(true)));
    });
  }

  EntriesCompanion _toCompanion(JournalEntry e) {
    return EntriesCompanion(
      id: Value(e.id),
      entryDate: Value(e.entryDate),
      createdAtUtc: Value(e.createdAtUtc.toUtc()),
      updatedAtUtc: Value(e.updatedAtUtc.toUtc()),
      title: Value(e.title),
      bodyDeltaJson: Value(e.bodyDeltaJson),
      plainText: Value(e.plainText),
      tagsJson: Value(jsonEncode(e.tags)),
      mood: Value(e.mood?.name),
      templateId: Value(e.templateId),
      revision: Value(e.revision),
      baseCloudRevision: Value(e.baseCloudRevision),
      cloudFileId: Value(e.cloudFileId),
      syncState: Value(e.syncState.name),
      isDeleted: Value(e.isDeleted),
      deletedAtUtc: Value(e.deletedAtUtc?.toUtc()),
      attachmentIdsJson: Value(jsonEncode(e.attachmentIds)),
      linkedGoalIdsJson: Value(jsonEncode(e.linkedGoalIds)),
      linkedOccasionIdsJson: Value(jsonEncode(e.linkedOccasionIds)),
    );
  }

  JournalEntry _mapEntry(Entry row) {
    return JournalEntry(
      id: row.id,
      entryDate: row.entryDate,
      createdAtUtc: row.createdAtUtc.toUtc(),
      updatedAtUtc: row.updatedAtUtc.toUtc(),
      title: row.title,
      bodyDeltaJson: row.bodyDeltaJson,
      plainText: row.plainText,
      tags: (jsonDecode(row.tagsJson) as List<dynamic>)
          .map((e) => e.toString())
          .toList(),
      mood: JournalMood.fromName(row.mood),
      templateId: row.templateId,
      revision: row.revision,
      baseCloudRevision: row.baseCloudRevision,
      cloudFileId: row.cloudFileId,
      syncState: EntrySyncState.values.firstWhere(
        (s) => s.name == row.syncState,
        orElse: () => EntrySyncState.pending,
      ),
      isDeleted: row.isDeleted,
      deletedAtUtc: row.deletedAtUtc?.toUtc(),
      attachmentIds: (jsonDecode(row.attachmentIdsJson) as List<dynamic>)
          .map((e) => e.toString())
          .toList(),
      linkedGoalIds: (jsonDecode(row.linkedGoalIdsJson) as List<dynamic>)
          .map((e) => e.toString())
          .toList(),
      linkedOccasionIds: (jsonDecode(row.linkedOccasionIdsJson) as List<dynamic>)
          .map((e) => e.toString())
          .toList(),
    );
  }
}
