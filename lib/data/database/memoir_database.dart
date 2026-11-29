import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'memoir_database.g.dart';

class Entries extends Table {
  TextColumn get id => text()();
  TextColumn get entryDate => text()(); // yyyy-MM-dd
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get updatedAtUtc => dateTime()();
  TextColumn get title => text().nullable()();
  TextColumn get bodyDeltaJson => text()();
  TextColumn get plainText => text()();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
  TextColumn get mood => text().nullable()();
  TextColumn get templateId => text().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get baseCloudRevision => text().nullable()();
  TextColumn get cloudFileId => text().nullable()();
  TextColumn get syncState => text().withDefault(const Constant('pending'))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAtUtc => dateTime().nullable()();
  TextColumn get attachmentIdsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get linkedGoalIdsJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get linkedOccasionIdsJson =>
      text().withDefault(const Constant('[]'))();

  @override
  Set<Column> get primaryKey => {id};
}

class Attachments extends Table {
  TextColumn get id => text()();
  TextColumn get entryId => text()();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get byteSize => integer()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();
  TextColumn get localRelativePath => text()();
  TextColumn get cloudFileId => text().nullable()();
  TextColumn get syncState => text().withDefault(const Constant('pending'))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAtUtc => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncConflicts extends Table {
  TextColumn get id => text()();
  TextColumn get entryId => text()();
  TextColumn get localSnapshotJson => text()();
  TextColumn get remoteSnapshotJson => text()();
  DateTimeColumn get detectedAtUtc => dateTime()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncQueueItems extends Table {
  TextColumn get id => text()();
  TextColumn get entityType => text()(); // 'entry' | 'attachment'
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // 'upsert' | 'delete'
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get nextRetryAtUtc => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Preferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class Goals extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
  TextColumn get startDate => text()(); // yyyy-MM-dd
  TextColumn get targetDate => text().nullable()(); // yyyy-MM-dd
  IntColumn get progressPercent => integer().withDefault(const Constant(0))();
  TextColumn get milestonesJson =>
      text().withDefault(const Constant('[]'))();
  TextColumn get status =>
      text().withDefault(const Constant('notStarted'))();
  BoolColumn get reminderEnabled =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get updatedAtUtc => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get baseCloudRevision => text().nullable()();
  TextColumn get cloudFileId => text().nullable()();
  TextColumn get syncState => text().withDefault(const Constant('pending'))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAtUtc => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Occasions extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get occasionDate => text()(); // yyyy-MM-dd
  TextColumn get occasionType =>
      text().withDefault(const Constant('personal'))();
  TextColumn get description => text().nullable()();
  TextColumn get recurrence => text().withDefault(const Constant('none'))();
  BoolColumn get reminderEnabled =>
      boolean().withDefault(const Constant(false))();
  IntColumn get reminderDaysBefore =>
      integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get updatedAtUtc => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get baseCloudRevision => text().nullable()();
  TextColumn get cloudFileId => text().nullable()();
  TextColumn get syncState => text().withDefault(const Constant('pending'))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAtUtc => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class DeletionTombstones extends Table {
  TextColumn get id => text()(); // '<entityType>:<entityId>'
  TextColumn get entityType => text()(); // 'entry' | 'attachment'
  TextColumn get entityId => text()();
  DateTimeColumn get deletedAtUtc => dateTime()();
  TextColumn get cloudFileId => text().nullable()();
  BoolColumn get syncedToCloud => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Entries,
    Attachments,
    SyncConflicts,
    SyncQueueItems,
    Preferences,
    Goals,
    Occasions,
    DeletionTombstones,
  ],
)
class MemoirDatabase extends _$MemoirDatabase {
  MemoirDatabase._(super.e);

  factory MemoirDatabase.openEncrypted({
    required String pragmaHexKey,
    File? customFile,
  }) {
    final executor = LazyDatabase(() async {
      final File file;
      if (customFile != null) {
        file = customFile;
      } else {
        final dir = await getApplicationSupportDirectory();
        file = File(p.join(dir.path, 'memoir_vault.sqlite'));
      }
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }

      return NativeDatabase.createInBackground(
        file,
        setup: (rawDb) {
          // Enforce SQLite3MultipleCiphers encryption via PRAGMA key + cipher check.
          rawDb.execute("PRAGMA key = \"x'$pragmaHexKey'\";");
          final cipherCheck = rawDb.select('PRAGMA cipher;');
          if (cipherCheck.isEmpty ||
              cipherCheck.first.values.first == null ||
              cipherCheck.first.values.first.toString().isEmpty) {
            throw StateError(
              'Database encryption engine is inactive (PRAGMA cipher empty).',
            );
          }
          // Verify database readability early if file already exists.
          rawDb.select('SELECT count(*) FROM sqlite_master;');
          rawDb.execute('PRAGMA foreign_keys = ON;');
        },
      );
    });
    return MemoirDatabase._(executor);
  }

  /// Constructor for isolated unit tests (e.g. NativeDatabase.memory()).
  factory MemoirDatabase.forTesting(QueryExecutor executor) =>
      MemoirDatabase._(executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_entries_date ON entries(entry_date);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_entries_updated ON entries(updated_at_utc DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_attachments_entry ON attachments(entry_id);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_goals_updated ON goals(updated_at_utc DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_occasions_date ON occasions(occasion_date);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_tombstones_entity ON deletion_tombstones(entity_type, entity_id);',
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Guard each ADD COLUMN — if the DB was created at a higher schema
        // version and then downgraded/reinstalled, the column may already exist.
        for (final col in [
          entries.linkedGoalIdsJson,
          entries.linkedOccasionIdsJson,
        ]) {
          try {
            await m.addColumn(entries, col);
          } catch (_) {
            // Column already exists — safe to ignore.
          }
        }
        try {
          await m.createTable(goals);
        } catch (_) {}
        try {
          await m.createTable(occasions);
        } catch (_) {}
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_goals_updated ON goals(updated_at_utc DESC);',
        );
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_occasions_date ON occasions(occasion_date);',
        );
      }
      if (from < 3) {
        try {
          await m.createTable(deletionTombstones);
        } catch (_) {}
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_tombstones_entity ON deletion_tombstones(entity_type, entity_id);',
        );
      }
    },
  );
}
