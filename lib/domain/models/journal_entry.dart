import 'dart:convert';

enum EntrySyncState { pending, synced, conflict, failed }

enum JournalMood {
  calm('Calm'),
  grateful('Grateful'),
  reflective('Reflective'),
  hopeful('Hopeful'),
  quiet('Quiet'),
  heavy('Heavy');

  const JournalMood(this.label);
  final String label;

  static JournalMood? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final m in values) {
      if (m.name == raw) return m;
    }
    return null;
  }
}

/// Core diary entry model supporting multiple entries per date, rich-text Quill Delta,
/// optional tags/mood/template, revision tracking, and soft-deletion tombstones.
class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.entryDate,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.title,
    required this.bodyDeltaJson,
    required this.plainText,
    this.tags = const [],
    this.mood,
    this.templateId,
    this.revision = 1,
    this.baseCloudRevision,
    this.cloudFileId,
    this.syncState = EntrySyncState.pending,
    this.isDeleted = false,
    this.deletedAtUtc,
    this.attachmentIds = const [],
  });

  final String id;

  /// Calendar date associated with this entry (`yyyy-MM-dd` in local diary time).
  final String entryDate;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final String? title;

  /// Rich-text Quill Delta JSON array encoded as string.
  final String bodyDeltaJson;

  /// Plaintext representation used for previews and encrypted local search.
  final String plainText;
  final List<String> tags;
  final JournalMood? mood;
  final String? templateId;
  final int revision;
  final String? baseCloudRevision;
  final String? cloudFileId;
  final EntrySyncState syncState;
  final bool isDeleted;
  final DateTime? deletedAtUtc;
  final List<String> attachmentIds;

  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) return t;
    final firstLine = plainText
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (firstLine.isEmpty) return 'Untitled reflection';
    return firstLine.length > 56
        ? '${firstLine.substring(0, 56).trimRight()}…'
        : firstLine;
  }

  String get previewText {
    final cleaned = plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return '';
    return cleaned.length > 140
        ? '${cleaned.substring(0, 140).trimRight()}…'
        : cleaned;
  }

  bool get isEmptyContent =>
      (title == null || title!.trim().isEmpty) &&
      plainText.trim().isEmpty &&
      attachmentIds.isEmpty;

  JournalEntry copyWith({
    String? entryDate,
    DateTime? createdAtUtc,
    DateTime? updatedAtUtc,
    String? title,
    bool clearTitle = false,
    String? bodyDeltaJson,
    String? plainText,
    List<String>? tags,
    JournalMood? mood,
    bool clearMood = false,
    String? templateId,
    bool clearTemplateId = false,
    int? revision,
    String? baseCloudRevision,
    bool clearBaseCloudRevision = false,
    String? cloudFileId,
    EntrySyncState? syncState,
    bool? isDeleted,
    DateTime? deletedAtUtc,
    bool clearDeletedAt = false,
    List<String>? attachmentIds,
  }) {
    return JournalEntry(
      id: id,
      entryDate: entryDate ?? this.entryDate,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      title: clearTitle ? null : (title ?? this.title),
      bodyDeltaJson: bodyDeltaJson ?? this.bodyDeltaJson,
      plainText: plainText ?? this.plainText,
      tags: tags ?? this.tags,
      mood: clearMood ? null : (mood ?? this.mood),
      templateId: clearTemplateId ? null : (templateId ?? this.templateId),
      revision: revision ?? this.revision,
      baseCloudRevision: clearBaseCloudRevision
          ? null
          : (baseCloudRevision ?? this.baseCloudRevision),
      cloudFileId: cloudFileId ?? this.cloudFileId,
      syncState: syncState ?? this.syncState,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAtUtc:
          clearDeletedAt ? null : (deletedAtUtc ?? this.deletedAtUtc),
      attachmentIds: attachmentIds ?? this.attachmentIds,
    );
  }

  Map<String, dynamic> toSyncJson() => {
    'schema': 1,
    'id': id,
    'entryDate': entryDate,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'title': title,
    'bodyDeltaJson': bodyDeltaJson,
    'plainText': plainText,
    'tags': tags,
    'mood': mood?.name,
    'templateId': templateId,
    'revision': revision,
    'baseCloudRevision': baseCloudRevision,
    'isDeleted': isDeleted,
    'deletedAtUtc': deletedAtUtc?.toUtc().toIso8601String(),
    'attachmentIds': attachmentIds,
  };

  factory JournalEntry.fromSyncJson(
    Map<String, dynamic> json, {
    String? cloudFileId,
    String? cloudRevision,
    EntrySyncState syncState = EntrySyncState.synced,
  }) {
    return JournalEntry(
      id: json['id'] as String,
      entryDate: json['entryDate'] as String,
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
      updatedAtUtc: DateTime.parse(json['updatedAtUtc'] as String).toUtc(),
      title: json['title'] as String?,
      bodyDeltaJson: json['bodyDeltaJson'] as String,
      plainText: (json['plainText'] as String?) ?? '',
      tags: (json['tags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      mood: JournalMood.fromName(json['mood'] as String?),
      templateId: json['templateId'] as String?,
      revision: (json['revision'] as int?) ?? 1,
      baseCloudRevision: cloudRevision ?? (json['baseCloudRevision'] as String?),
      cloudFileId: cloudFileId,
      syncState: syncState,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      deletedAtUtc: json['deletedAtUtc'] != null
          ? DateTime.parse(json['deletedAtUtc'] as String).toUtc()
          : null,
      attachmentIds: (json['attachmentIds'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  String toJsonString() => jsonEncode(toSyncJson());

  factory JournalEntry.fromJsonString(String raw) =>
      JournalEntry.fromSyncJson(jsonDecode(raw) as Map<String, dynamic>);
}
