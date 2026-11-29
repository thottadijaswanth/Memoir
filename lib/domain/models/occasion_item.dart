import 'dart:convert';

import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/domain/models/journal_entry.dart';

enum OccasionType {
  birthday('Birthday'),
  anniversary('Anniversary'),
  celebration('Celebration'),
  personal('Personal'),
  other('Other');

  const OccasionType(this.label);
  final String label;

  static OccasionType fromName(String? raw) {
    if (raw == null || raw.isEmpty) return OccasionType.personal;
    for (final t in values) {
      if (t.name == raw) return t;
    }
    return OccasionType.other;
  }
}

enum OccasionRecurrence {
  none('One-time'),
  yearly('Yearly');

  const OccasionRecurrence(this.label);
  final String label;

  static OccasionRecurrence fromName(String? raw) {
    if (raw == null || raw.isEmpty) return OccasionRecurrence.none;
    for (final r in values) {
      if (r.name == raw) return r;
    }
    return OccasionRecurrence.none;
  }
}

/// Meaningful occasion or recurring date stored independently in encrypted SQLite.
class OccasionItem {
  const OccasionItem({
    required this.id,
    required this.name,
    required this.occasionDate,
    this.occasionType = OccasionType.personal,
    this.description,
    this.recurrence = OccasionRecurrence.none,
    this.reminderEnabled = false,
    this.reminderDaysBefore = 1,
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
  final String name;
  final String occasionDate; // yyyy-MM-dd
  final OccasionType occasionType;
  final String? description;
  final OccasionRecurrence recurrence;
  final bool reminderEnabled;
  final int reminderDaysBefore;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final int revision;
  final String? baseCloudRevision;
  final String? cloudFileId;
  final EntrySyncState syncState;
  final bool isDeleted;
  final DateTime? deletedAtUtc;

  DateTime get baseDate => MemoirDateFormats.fromDayKey(occasionDate);

  /// Calendar occurrence inside [year], clamping Feb 29 to Feb 28 in non-leap years.
  DateTime occurrenceInYear(int year) {
    final base = baseDate;
    return MemoirDateFormats.safeDateInYear(year, base.month, base.day);
  }

  /// Whether this occasion falls on the local calendar [dayKey] (`yyyy-MM-dd`).
  bool occursOnDayKey(String dayKey) {
    if (recurrence == OccasionRecurrence.none) {
      return occasionDate == dayKey;
    }
    final target = MemoirDateFormats.fromDayKey(dayKey);
    final base = baseDate;
    if (target.year < base.year) return false;
    final inYear = occurrenceInYear(target.year);
    return inYear.year == target.year &&
        inYear.month == target.month &&
        inYear.day == target.day;
  }

  /// Returns the next calendar occurrence on or after [referenceDate]'s local day,
  /// or `null` for past non-recurring occasions.
  DateTime? nextOccurrenceOnOrAfter([DateTime? referenceDate]) {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final base = baseDate;
    if (recurrence == OccasionRecurrence.none) {
      final single = DateTime(base.year, base.month, base.day);
      return single.isBefore(today) ? null : single;
    }
    final startYear = today.year >= base.year ? today.year : base.year;
    final thisYear = occurrenceInYear(startYear);
    if (!thisYear.isBefore(today)) {
      return thisYear;
    }
    return occurrenceInYear(startYear + 1);
  }

  bool isUpcoming([DateTime? referenceDate]) =>
      nextOccurrenceOnOrAfter(referenceDate) != null;

  bool isReminderActiveToday([DateTime? referenceDate]) {
    if (!reminderEnabled) return false;
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final next = nextOccurrenceOnOrAfter(today);
    if (next == null) return false;
    final triggerDate = DateTime(
      next.year,
      next.month,
      next.day - reminderDaysBefore.clamp(0, 30),
    );
    return !today.isBefore(triggerDate) && !today.isAfter(next);
  }

  OccasionItem copyWith({
    String? name,
    String? occasionDate,
    OccasionType? occasionType,
    String? description,
    bool clearDescription = false,
    OccasionRecurrence? recurrence,
    bool? reminderEnabled,
    int? reminderDaysBefore,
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
    return OccasionItem(
      id: id,
      name: name ?? this.name,
      occasionDate: occasionDate ?? this.occasionDate,
      occasionType: occasionType ?? this.occasionType,
      description: clearDescription ? null : (description ?? this.description),
      recurrence: recurrence ?? this.recurrence,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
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
    'name': name,
    'occasionDate': occasionDate,
    'occasionType': occasionType.name,
    'description': description,
    'recurrence': recurrence.name,
    'reminderEnabled': reminderEnabled,
    'reminderDaysBefore': reminderDaysBefore,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'revision': revision,
    'baseCloudRevision': baseCloudRevision,
    'isDeleted': isDeleted,
    'deletedAtUtc': deletedAtUtc?.toUtc().toIso8601String(),
  };

  factory OccasionItem.fromSyncJson(
    Map<String, dynamic> json, {
    String? cloudFileId,
    String? cloudRevision,
    EntrySyncState syncState = EntrySyncState.synced,
  }) {
    return OccasionItem(
      id: json['id'] as String,
      name: (json['name'] as String?) ?? '',
      occasionDate: json['occasionDate'] as String,
      occasionType: OccasionType.fromName(json['occasionType'] as String?),
      description: json['description'] as String?,
      recurrence: OccasionRecurrence.fromName(json['recurrence'] as String?),
      reminderEnabled: (json['reminderEnabled'] as bool?) ?? false,
      reminderDaysBefore: (json['reminderDaysBefore'] as int?) ?? 1,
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

  factory OccasionItem.fromJsonString(String raw) =>
      OccasionItem.fromSyncJson(jsonDecode(raw) as Map<String, dynamic>);
}
