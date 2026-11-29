import 'dart:convert';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

/// Metadata for an encrypted object stored in Google Drive's App Data Folder.
class CloudRecordDescriptor {
  const CloudRecordDescriptor({
    required this.fileId,
    required this.name,
    required this.revision,
    this.modifiedTimeUtc,
    this.appProperties = const {},
  });

  final String fileId;
  final String name;
  final String revision;
  final DateTime? modifiedTimeUtc;
  final Map<String, String> appProperties;
}

/// Abstract Drive App Data Folder client enabling production Google Drive API usage
/// as well as deterministic automated sync and security tests.
abstract interface class DriveCloudClient {
  Future<List<CloudRecordDescriptor>> listAppDataFiles();
  Future<String> downloadTextFile(String fileId);
  Future<CloudRecordDescriptor> upsertTextFile({
    String? existingFileId,
    required String opaqueFileName,
    required String content,
    Map<String, String> appProperties = const {},
  });
  Future<void> deleteFile(String fileId);
}

/// Production Google Drive App Data Folder client backed by `googleapis/drive/v3.dart`.
class GoogleDriveAppDataClient implements DriveCloudClient {
  GoogleDriveAppDataClient(http.Client authenticatedClient)
    : _api = drive.DriveApi(authenticatedClient);

  final drive.DriveApi _api;

  @override
  Future<List<CloudRecordDescriptor>> listAppDataFiles() async {
    final results = <CloudRecordDescriptor>[];
    String? pageToken;
    do {
      final list = await _api.files.list(
        spaces: 'appDataFolder',
        pageSize: 100,
        pageToken: pageToken,
        $fields:
            'nextPageToken, files(id, name, version, modifiedTime, appProperties)',
      );
      for (final f in list.files ?? const <drive.File>[]) {
        if (f.id == null || f.name == null) continue;
        results.add(
          CloudRecordDescriptor(
            fileId: f.id!,
            name: f.name!,
            revision: (f.version ?? 1).toString(),
            modifiedTimeUtc: f.modifiedTime?.toUtc(),
            appProperties: {
              for (final entry in (f.appProperties ?? const {}).entries)
                if (entry.value != null) entry.key: entry.value!,
            },
          ),
        );
      }
      pageToken = list.nextPageToken;
    } while (pageToken != null && pageToken.isNotEmpty);
    return results;
  }

  @override
  Future<String> downloadTextFile(String fileId) async {
    final media = await _api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    );
    if (media is! drive.Media) {
      throw StateError('Unexpected Drive download response.');
    }
    final chunks = <int>[];
    await for (final chunk in media.stream) {
      chunks.addAll(chunk);
    }
    return utf8.decode(chunks);
  }

  @override
  Future<CloudRecordDescriptor> upsertTextFile({
    String? existingFileId,
    required String opaqueFileName,
    required String content,
    Map<String, String> appProperties = const {},
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final media = drive.Media(
      Stream<List<int>>.value(bytes),
      bytes.length,
      contentType: 'application/json',
    );

    final drive.File result;
    if (existingFileId != null) {
      final metadata = drive.File()
        ..name = opaqueFileName
        ..appProperties = appProperties;
      result = await _api.files.update(
        metadata,
        existingFileId,
        uploadMedia: media,
        $fields: 'id, name, version, modifiedTime, appProperties',
      );
    } else {
      final metadata = drive.File()
        ..name = opaqueFileName
        ..parents = ['appDataFolder']
        ..appProperties = appProperties;
      result = await _api.files.create(
        metadata,
        uploadMedia: media,
        $fields: 'id, name, version, modifiedTime, appProperties',
      );
    }

    return CloudRecordDescriptor(
      fileId: result.id!,
      name: result.name ?? opaqueFileName,
      revision: (result.version ?? 1).toString(),
      modifiedTimeUtc: result.modifiedTime?.toUtc(),
      appProperties: result.appProperties != null
          ? {
              for (final entry in result.appProperties!.entries)
                if (entry.value != null) entry.key: entry.value!,
            }
          : appProperties,
    );
  }

  @override
  Future<void> deleteFile(String fileId) async {
    await _api.files.delete(fileId);
  }
}
