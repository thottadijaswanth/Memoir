import 'package:memoir/domain/models/journal_entry.dart';

/// Encrypted image attachment metadata. Actual file bytes are stored AES-256-GCM
/// encrypted on disk and in Google Drive App Data Folder.
class JournalAttachment {
  const JournalAttachment({
    required this.id,
    required this.entryId,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    required this.width,
    required this.height,
    required this.localRelativePath,
    this.cloudFileId,
    this.syncState = EntrySyncState.pending,
    this.isDeleted = false,
    required this.createdAtUtc,
  });

  final String id;
  final String entryId;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final int width;
  final int height;
  final String localRelativePath;
  final String? cloudFileId;
  final EntrySyncState syncState;
  final bool isDeleted;
  final DateTime createdAtUtc;

  JournalAttachment copyWith({
    String? cloudFileId,
    EntrySyncState? syncState,
    bool? isDeleted,
  }) {
    return JournalAttachment(
      id: id,
      entryId: entryId,
      fileName: fileName,
      mimeType: mimeType,
      byteSize: byteSize,
      width: width,
      height: height,
      localRelativePath: localRelativePath,
      cloudFileId: cloudFileId ?? this.cloudFileId,
      syncState: syncState ?? this.syncState,
      isDeleted: isDeleted ?? this.isDeleted,
      createdAtUtc: createdAtUtc,
    );
  }

  Map<String, dynamic> toSyncJson() => {
    'id': id,
    'entryId': entryId,
    'fileName': fileName,
    'mimeType': mimeType,
    'byteSize': byteSize,
    'width': width,
    'height': height,
    'isDeleted': isDeleted,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
  };

  factory JournalAttachment.fromSyncJson(
    Map<String, dynamic> json, {
    required String localRelativePath,
    String? cloudFileId,
    EntrySyncState syncState = EntrySyncState.synced,
  }) {
    return JournalAttachment(
      id: json['id'] as String,
      entryId: json['entryId'] as String,
      fileName: json['fileName'] as String,
      mimeType: (json['mimeType'] as String?) ?? 'image/jpeg',
      byteSize: (json['byteSize'] as int?) ?? 0,
      width: (json['width'] as int?) ?? 0,
      height: (json['height'] as int?) ?? 0,
      localRelativePath: localRelativePath,
      cloudFileId: cloudFileId,
      syncState: syncState,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      createdAtUtc: DateTime.parse(json['createdAtUtc'] as String).toUtc(),
    );
  }
}
