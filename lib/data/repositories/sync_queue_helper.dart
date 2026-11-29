import 'package:drift/drift.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:uuid/uuid.dart';

/// Enqueues or refreshes a pending sync operation for [entityType] / [entityId].
Future<void> enqueueSyncQueueItem(
  MemoirDatabase db, {
  required String entityType,
  required String entityId,
  required String operation,
  Uuid uuid = const Uuid(),
}) async {
  final existing = await (db.select(db.syncQueueItems)
        ..where(
          (t) =>
              t.entityType.equals(entityType) & t.entityId.equals(entityId),
        ))
      .getSingleOrNull();
  final now = DateTime.now().toUtc();
  if (existing != null) {
    await (db.update(db.syncQueueItems)..where((t) => t.id.equals(existing.id)))
        .write(
      SyncQueueItemsCompanion(
        operation: Value(operation),
        nextRetryAtUtc: const Value(null),
      ),
    );
  } else {
    await db.into(db.syncQueueItems).insert(
          SyncQueueItemsCompanion.insert(
            id: uuid.v4(),
            entityType: entityType,
            entityId: entityId,
            operation: operation,
            createdAtUtc: now,
          ),
        );
  }
}
