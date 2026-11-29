import 'dart:convert';

import 'package:memoir/domain/models/journal_entry.dart';

enum GoalStatus {
  notStarted('Not started'),
  inProgress('In progress'),
  completed('Completed'),
  paused('Paused');

  const GoalStatus(this.label);
  final String label;

  static GoalStatus fromName(String? raw) {
    if (raw == null || raw.isEmpty) return GoalStatus.notStarted;
    for (final s in values) {
      if (s.name == raw) return s;
    }
    return GoalStatus.notStarted;
  }
}

class GoalMilestone {
  const GoalMilestone({
    required this.id,
    required this.title,
    this.targetDate,
    this.isCompleted = false,
    this.completedAtUtc,
  });

  final String id;
  final String title;
  final String? targetDate; // yyyy-MM-dd
  final bool isCompleted;
  final DateTime? completedAtUtc;

  GoalMilestone copyWith({
    String? title,
    String? targetDate,
    bool clearTargetDate = false,
    bool? isCompleted,
    DateTime? completedAtUtc,
    bool clearCompletedAt = false,
  }) {
    return GoalMilestone(
      id: id,
      title: title ?? this.title,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
      isCompleted: isCompleted ?? this.isCompleted,
      completedAtUtc: clearCompletedAt
          ? null
          : (completedAtUtc ?? this.completedAtUtc),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'targetDate': targetDate,
    'isCompleted': isCompleted,
    'completedAtUtc': completedAtUtc?.toUtc().toIso8601String(),
  };

  factory GoalMilestone.fromJson(Map<String, dynamic> json) => GoalMilestone(
    id: json['id'] as String,
    title: (json['title'] as String?) ?? '',
    targetDate: json['targetDate'] as String?,
    isCompleted: (json['isCompleted'] as bool?) ?? false,
    completedAtUtc: json['completedAtUtc'] != null
        ? DateTime.tryParse(json['completedAtUtc'] as String)?.toUtc()
        : null,
  );
}

/// Personal objective stored independently in encrypted SQLite and optionally
/// linked from diary entries.
class GoalItem {
  const GoalItem({
    required this.id,
    required this.title,
    this.description,
    required this.startDate,
    this.targetDate,
    this.progressPercent = 0,
    this.milestones = const [],
    this.status = GoalStatus.notStarted,
    this.reminderEnabled = false,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.revision = 1,
    this.baseCloudRevision,
    this.cloudFileId,
    this.syncState = EntrySyncState.pending,
    this.isDeleted = false,
    this.deletedAtUtc,
  });

  final String id;
  final String title;
  final String? description;
  final String startDate; // yyyy-MM-dd
  final String? targetDate; // yyyy-MM-dd
  final int progressPercent;
  final List<GoalMilestone> milestones;
  final GoalStatus status;
  final bool reminderEnabled;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final int revision;
  final String? baseCloudRevision;
  final String? cloudFileId;
  final EntrySyncState syncState;
  final bool isDeleted;
  final DateTime? deletedAtUtc;

  int get completedMilestonesCount =>
      milestones.where((m) => m.isCompleted).length;

  /// Calculates milestone completion percentage when milestones are defined.
  int get milestoneProgressPercent {
    if (milestones.isEmpty) return progressPercent.clamp(0, 100);
    return ((completedMilestonesCount / milestones.length) * 100)
        .round()
        .clamp(0, 100);
  }

  int get effectiveProgress =>
      status == GoalStatus.completed ? 100 : progressPercent.clamp(0, 100);

  GoalItem copyWith({
    String? title,
    String? description,
    bool clearDescription = false,
    String? startDate,
    String? targetDate,
    bool clearTargetDate = false,
    int? progressPercent,
    List<GoalMilestone>? milestones,
    GoalStatus? status,
    bool? reminderEnabled,
    DateTime? createdAtUtc,
    DateTime? updatedAtUtc,
    int? revision,
    String? baseCloudRevision,
    bool clearBaseCloudRevision = false,
    String? cloudFileId,
    EntrySyncState? syncState,
    bool? isDeleted,
    DateTime? deletedAtUtc,
    bool clearDeletedAt = false,
  }) {
    return GoalItem(
      id: id,
      title: title ?? this.title,
      description: clearDescription ? null : (description ?? this.description),
      startDate: startDate ?? this.startDate,
      targetDate: clearTargetDate ? null : (targetDate ?? this.targetDate),
      progressPercent: (progressPercent ?? this.progressPercent).clamp(0, 100),
      milestones: milestones ?? this.milestones,
      status: status ?? this.status,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      revision: revision ?? this.revision,
      baseCloudRevision: clearBaseCloudRevision
          ? null
          : (baseCloudRevision ?? this.baseCloudRevision),
      cloudFileId: cloudFileId ?? this.cloudFileId,
      syncState: syncState ?? this.syncState,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAtUtc:
          clearDeletedAt ? null : (deletedAtUtc ?? this.deletedAtUtc),
    );
  }

  Map<String, dynamic> toSyncJson() => {
    'schema': 1,
    'id': id,
    'title': title,
    'description': description,
    'startDate': startDate,
    'targetDate': targetDate,
    'progressPercent': progressPercent,
    'milestones': milestones.map((m) => m.toJson()).toList(),
    'status': status.name,
    'reminderEnabled': reminderEnabled,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'revision': revision,
    'baseCloudRevision': baseCloudRevision,
    'isDeleted': isDeleted,
    'deletedAtUtc': deletedAtUtc?.toUtc().toIso8601String(),
  };

  factory GoalItem.fromSyncJson(
    Map<String, dynamic> json, {
    String? cloudFileId,
    String? cloudRevision,
    EntrySyncState syncState = EntrySyncState.synced,
  }) {
    return GoalItem(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? '',
      description: json['description'] as String?,
      startDate: json['startDate'] as String,
      targetDate: json['targetDate'] as String?,
      progressPercent: ((json['progressPercent'] as int?) ?? 0).clamp(0, 100),
      milestones: (json['milestones'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(GoalMilestone.fromJson)
          .toList(),
      status: GoalStatus.fromName(json['status'] as String?),
      reminderEnabled: (json['reminderEnabled'] as bool?) ?? false,
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
      revision: (json['revision'] as int?) ?? 1,
      baseCloudRevision: cloudRevision ?? (json['baseCloudRevision'] as String?),
      cloudFileId: cloudFileId,
      syncState: syncState,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      deletedAtUtc: json['deletedAtUtc'] != null
          ? DateTime.parse(json['deletedAtUtc'] as String).toUtc()
          : null,
    );
  }

  String toJsonString() => jsonEncode(toSyncJson());

  factory GoalItem.fromJsonString(String raw) =>
      GoalItem.fromSyncJson(jsonDecode(raw) as Map<String, dynamic>);
}
