import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/sync_queue_helper.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:uuid/uuid.dart';

/// Encrypted local repository for personal goals and milestones.
class GoalRepository {
  GoalRepository(this._db);

  final MemoirDatabase _db;
  static const _uuid = Uuid();

  Stream<List<GoalItem>> watchActiveGoals() {
    final query = (_db.select(_db.goals)
          ..where((t) => t.isDeleted.equals(false))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAtUtc)]));
    return query.watch().map((rows) => rows.map(_mapGoal).toList());
  }

  Future<List<GoalItem>> getAllGoals({bool includeDeleted = false}) async {
    final query = _db.select(_db.goals);
    if (!includeDeleted) {
      query.where((t) => t.isDeleted.equals(false));
    }
    query.orderBy([(t) => OrderingTerm.desc(t.updatedAtUtc)]);
    final rows = await query.get();
    return rows.map(_mapGoal).toList();
  }

  Future<GoalItem?> getGoalById(String id) async {
    final row = await (_db.select(_db.goals)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapGoal(row);
  }

  Future<GoalItem> createOrUpdateGoal({
    String? id,
    required String title,
    String? description,
    required String startDate,
    String? targetDate,
    int? progressPercent,
    List<GoalMilestone>? milestones,
    GoalStatus? status,
    bool? reminderEnabled,
  }) async {
    final now = DateTime.now().toUtc();
    final effectiveId = id ?? _uuid.v4();
    final existing = await getGoalById(effectiveId);

    final nextMilestones = milestones ?? existing?.milestones ?? const [];
    final nextStatus = status ?? existing?.status ?? GoalStatus.notStarted;
    final nextProgress = (progressPercent ??
            existing?.progressPercent ??
            0)
        .clamp(0, 100);

    final goal = GoalItem(
      id: effectiveId,
      title: title.trim(),
      description:
          description?.trim().isEmpty == true ? null : description?.trim(),
      startDate: startDate,
      targetDate: targetDate,
      progressPercent:
          nextStatus == GoalStatus.completed ? 100 : nextProgress,
      milestones: nextMilestones,
      status: nextStatus,
      reminderEnabled: reminderEnabled ?? existing?.reminderEnabled ?? false,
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
      await _db.into(_db.goals).insertOnConflictUpdate(_toCompanion(goal));
      await enqueueSyncQueueItem(
        _db,
        entityType: 'goal',
        entityId: goal.id,
        operation: 'upsert',
        uuid: _uuid,
      );
    });
    return goal;
  }

  Future<GoalItem?> toggleMilestone(String goalId, String milestoneId) async {
    final existing = await getGoalById(goalId);
    if (existing == null || existing.isDeleted) return null;
    final now = DateTime.now().toUtc();
    final updatedMilestones = existing.milestones.map((m) {
      if (m.id != milestoneId) return m;
      final completed = !m.isCompleted;
      return m.copyWith(
        isCompleted: completed,
        completedAtUtc: completed ? now : null,
        clearCompletedAt: !completed,
      );
    }).toList();

    final completedCount = updatedMilestones.where((m) => m.isCompleted).length;
    final computedProgress = updatedMilestones.isEmpty
        ? existing.progressPercent
        : ((completedCount / updatedMilestones.length) * 100)
            .round()
            .clamp(0, 100);

    var nextStatus = existing.status;
    if (updatedMilestones.isNotEmpty) {
      if (completedCount == updatedMilestones.length) {
        nextStatus = GoalStatus.completed;
      } else if (existing.status == GoalStatus.completed ||
          (existing.status == GoalStatus.notStarted && completedCount > 0)) {
        nextStatus = GoalStatus.inProgress;
      }
    }

    return createOrUpdateGoal(
      id: existing.id,
      title: existing.title,
      description: existing.description,
      startDate: existing.startDate,
      targetDate: existing.targetDate,
      progressPercent: computedProgress,
      milestones: updatedMilestones,
      status: nextStatus,
      reminderEnabled: existing.reminderEnabled,
    );
  }

  Future<void> softDeleteGoal(String id) async {
    final existing = await getGoalById(id);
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
      await _db.into(_db.goals).insertOnConflictUpdate(_toCompanion(updated));
      await enqueueSyncQueueItem(
        _db,
        entityType: 'goal',
        entityId: id,
        operation: 'delete',
        uuid: _uuid,
      );
    });
  }

  Future<void> applySyncedRemoteGoal(GoalItem remote) async {
    await _db.into(_db.goals).insertOnConflictUpdate(
          _toCompanion(remote.copyWith(syncState: EntrySyncState.synced)),
        );
  }

  /// Imports a goal from backup without overwriting newer local edits.
  Future<bool> importBackupGoal(GoalItem imported) async {
    final existing = await getGoalById(imported.id);
    if (existing != null &&
        !imported.updatedAtUtc.isAfter(existing.updatedAtUtc)) {
      return false;
    }
    await _db.into(_db.goals).insertOnConflictUpdate(
          _toCompanion(imported.copyWith(syncState: EntrySyncState.pending)),
        );
    await enqueueSyncQueueItem(
      _db,
      entityType: 'goal',
      entityId: imported.id,
      operation: imported.isDeleted ? 'delete' : 'upsert',
      uuid: _uuid,
    );
    return true;
  }

  Future<void> markGoalSynced({
    required String goalId,
    required String cloudFileId,
    required String cloudRevision,
  }) async {
    await (_db.update(_db.goals)..where((t) => t.id.equals(goalId))).write(
      GoalsCompanion(
        cloudFileId: Value(cloudFileId),
        baseCloudRevision: Value(cloudRevision),
        syncState: const Value('synced'),
      ),
    );
  }

  Future<void> markGoalSyncFailed(String goalId) async {
    await (_db.update(_db.goals)..where((t) => t.id.equals(goalId))).write(
      const GoalsCompanion(syncState: Value('failed')),
    );
  }

  GoalsCompanion _toCompanion(GoalItem g) {
    return GoalsCompanion(
      id: Value(g.id),
      title: Value(g.title),
      description: Value(g.description),
      startDate: Value(g.startDate),
      targetDate: Value(g.targetDate),
      progressPercent: Value(g.progressPercent),
      milestonesJson: Value(
        jsonEncode(g.milestones.map((m) => m.toJson()).toList()),
      ),
      status: Value(g.status.name),
      reminderEnabled: Value(g.reminderEnabled),
      createdAtUtc: Value(g.createdAtUtc.toUtc()),
      updatedAtUtc: Value(g.updatedAtUtc.toUtc()),
      revision: Value(g.revision),
      baseCloudRevision: Value(g.baseCloudRevision),
      cloudFileId: Value(g.cloudFileId),
      syncState: Value(g.syncState.name),
      isDeleted: Value(g.isDeleted),
      deletedAtUtc: Value(g.deletedAtUtc?.toUtc()),
    );
  }

  GoalItem _mapGoal(Goal row) {
    final rawMilestones = jsonDecode(row.milestonesJson) as List<dynamic>;
    return GoalItem(
      id: row.id,
      title: row.title,
      description: row.description,
      startDate: row.startDate,
      targetDate: row.targetDate,
      progressPercent: row.progressPercent,
      milestones: rawMilestones
          .whereType<Map<String, dynamic>>()
          .map(GoalMilestone.fromJson)
          .toList(),
      status: GoalStatus.fromName(row.status),
      reminderEnabled: row.reminderEnabled,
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
