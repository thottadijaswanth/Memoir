import 'package:drift/drift.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/sync_queue_helper.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:uuid/uuid.dart';

/// Encrypted local repository for meaningful occasions and recurring dates.
class OccasionRepository {
  OccasionRepository(this._db);

  final MemoirDatabase _db;
  static const _uuid = Uuid();

  Stream<List<OccasionItem>> watchActiveOccasions() {
    final query = (_db.select(_db.occasions)
          ..where((t) => t.isDeleted.equals(false))
          ..orderBy([(t) => OrderingTerm.asc(t.occasionDate)]));
    return query.watch().map((rows) => rows.map(_mapOccasion).toList());
  }

  Future<List<OccasionItem>> getAllOccasions({
    bool includeDeleted = false,
  }) async {
    final query = _db.select(_db.occasions);
    if (!includeDeleted) {
      query.where((t) => t.isDeleted.equals(false));
    }
    query.orderBy([(t) => OrderingTerm.asc(t.occasionDate)]);
    final rows = await query.get();
    return rows.map(_mapOccasion).toList();
  }

  Future<OccasionItem?> getOccasionById(String id) async {
    final row = await (_db.select(_db.occasions)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapOccasion(row);
  }

  Future<OccasionItem> createOrUpdateOccasion({
    String? id,
    required String name,
    required String occasionDate,
    OccasionType occasionType = OccasionType.personal,
    String? description,
    OccasionRecurrence recurrence = OccasionRecurrence.none,
    bool reminderEnabled = false,
    int reminderDaysBefore = 1,
  }) async {
    final now = DateTime.now().toUtc();
    final effectiveId = id ?? _uuid.v4();
    final existing = await getOccasionById(effectiveId);

    final occasion = OccasionItem(
      id: effectiveId,
      name: name.trim(),
      occasionDate: occasionDate,
      occasionType: occasionType,
      description:
          description?.trim().isEmpty == true ? null : description?.trim(),
      recurrence: recurrence,
      reminderEnabled: reminderEnabled,
      reminderDaysBefore: reminderDaysBefore.clamp(0, 30),
      createdAtUtc: existing?.createdAtUtc ?? now,
      updatedAtUtc: now,
      revision: (existing?.revision ?? 0) + 1,
      baseCloudRevision: existing?.baseCloudRevision,
      cloudFileId: existing?.cloudFileId,
      syncState: EntrySyncState.pending,
      isDeleted: false,
      deletedAtUtc: null,
    );

    await _db.transaction(() async {
      await _db.into(_db.occasions).insertOnConflictUpdate(
            _toCompanion(occasion),
          );
      await enqueueSyncQueueItem(
        _db,
        entityType: 'occasion',
        entityId: occasion.id,
        operation: 'upsert',
        uuid: _uuid,
      );
    });
    return occasion;
  }

  Future<void> softDeleteOccasion(String id) async {
    final existing = await getOccasionById(id);
    if (existing == null || existing.isDeleted) return;
    final now = DateTime.now().toUtc();
    final updated = existing.copyWith(
      isDeleted: true,
      deletedAtUtc: now,
      updatedAtUtc: now,
      revision: existing.revision + 1,
      syncState: EntrySyncState.pending,
    );
    await _db.transaction(() async {
      await _db.into(_db.occasions).insertOnConflictUpdate(
            _toCompanion(updated),
          );
      await enqueueSyncQueueItem(
        _db,
        entityType: 'occasion',
        entityId: id,
        operation: 'delete',
        uuid: _uuid,
      );
    });
  }

  Future<void> applySyncedRemoteOccasion(OccasionItem remote) async {
    await _db.into(_db.occasions).insertOnConflictUpdate(
          _toCompanion(remote.copyWith(syncState: EntrySyncState.synced)),
        );
  }

  /// Imports an occasion from backup without overwriting newer local edits.
  Future<bool> importBackupOccasion(OccasionItem imported) async {
    final existing = await getOccasionById(imported.id);
    if (existing != null &&
        !imported.updatedAtUtc.isAfter(existing.updatedAtUtc)) {
      return false;
    }
    await _db.into(_db.occasions).insertOnConflictUpdate(
          _toCompanion(imported.copyWith(syncState: EntrySyncState.pending)),
        );
    await enqueueSyncQueueItem(
      _db,
      entityType: 'occasion',
      entityId: imported.id,
      operation: imported.isDeleted ? 'delete' : 'upsert',
      uuid: _uuid,
    );
    return true;
  }

  Future<void> markOccasionSynced({
    required String occasionId,
    required String cloudFileId,
    required String cloudRevision,
  }) async {
    await (_db.update(_db.occasions)..where((t) => t.id.equals(occasionId)))
        .write(
      OccasionsCompanion(
        cloudFileId: Value(cloudFileId),
        baseCloudRevision: Value(cloudRevision),
        syncState: const Value('synced'),
      ),
    );
  }

  Future<void> markOccasionSyncFailed(String occasionId) async {
    await (_db.update(_db.occasions)..where((t) => t.id.equals(occasionId)))
        .write(
      const OccasionsCompanion(syncState: Value('failed')),
    );
  }

  OccasionsCompanion _toCompanion(OccasionItem o) {
    return OccasionsCompanion(
      id: Value(o.id),
      name: Value(o.name),
      occasionDate: Value(o.occasionDate),
      occasionType: Value(o.occasionType.name),
      description: Value(o.description),
      recurrence: Value(o.recurrence.name),
      reminderEnabled: Value(o.reminderEnabled),
      reminderDaysBefore: Value(o.reminderDaysBefore),
      createdAtUtc: Value(o.createdAtUtc.toUtc()),
      updatedAtUtc: Value(o.updatedAtUtc.toUtc()),
      revision: Value(o.revision),
      baseCloudRevision: Value(o.baseCloudRevision),
      cloudFileId: Value(o.cloudFileId),
      syncState: Value(o.syncState.name),
      isDeleted: Value(o.isDeleted),
      deletedAtUtc: Value(o.deletedAtUtc?.toUtc()),
    );
  }

  OccasionItem _mapOccasion(Occasion row) {
    return OccasionItem(
      id: row.id,
      name: row.name,
      occasionDate: row.occasionDate,
      occasionType: OccasionType.fromName(row.occasionType),
      description: row.description,
      recurrence: OccasionRecurrence.fromName(row.recurrence),
      reminderEnabled: row.reminderEnabled,
      reminderDaysBefore: row.reminderDaysBefore,
      createdAtUtc: row.createdAtUtc.toUtc(),
      updatedAtUtc: row.updatedAtUtc.toUtc(),
      revision: row.revision,
      baseCloudRevision: row.baseCloudRevision,
      cloudFileId: row.cloudFileId,
      syncState: EntrySyncState.values.firstWhere(
        (s) => s.name == row.syncState,
        orElse: () => EntrySyncState.pending,
      ),
      isDeleted: row.isDeleted,
      deletedAtUtc: row.deletedAtUtc?.toUtc(),
    );
  }
}
