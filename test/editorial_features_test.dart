import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_theme.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/editorial_components.dart';
import 'package:memoir/core/widgets/memoir_scaffold.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/goal_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/data/repositories/occasion_repository.dart';
import 'package:memoir/domain/models/app_settings.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/features/calendar/calendar_screen.dart';
import 'package:memoir/features/goals/goals_screen.dart';
import 'package:memoir/features/home/home_screen.dart';
import 'package:memoir/features/journal/timeline_screen.dart';
import 'package:memoir/features/occasions/occasions_screen.dart';
import 'package:memoir/features/settings/settings_screen.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/security/storage/secure_key_store.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

class _FakeDriveClient implements DriveCloudClient {
  final Map<String, ({String id, String name, String content, int rev})> _map =
      {};
  int _seq = 1;

  List<String> get fileNames => _map.values.map((e) => e.name).toList();
  String? contentForName(String name) =>
      _map.values.where((e) => e.name == name).firstOrNull?.content;

  @override
  Future<void> deleteFile(String fileId) async => _map.remove(fileId);

  @override
  Future<String> downloadTextFile(String fileId) async => _map[fileId]!.content;

  @override
  Future<List<CloudRecordDescriptor>> listAppDataFiles() async {
    return _map.values
        .map(
          (f) => CloudRecordDescriptor(
            fileId: f.id,
            name: f.name,
            revision: f.rev.toString(),
            modifiedTimeUtc: DateTime.now().toUtc(),
          ),
        )
        .toList();
  }

  @override
  Future<CloudRecordDescriptor> upsertTextFile({
    String? existingFileId,
    required String opaqueFileName,
    required String content,
    Map<String, String> appProperties = const {},
  }) async {
    final id = existingFileId ?? 'drv_${_seq++}';
    final rev = (_map[id]?.rev ?? 0) + 1;
    _map[id] = (id: id, name: opaqueFileName, content: content, rev: rev);
    return CloudRecordDescriptor(
      fileId: id,
      name: opaqueFileName,
      revision: rev.toString(),
      modifiedTimeUtc: DateTime.now().toUtc(),
      appProperties: appProperties,
    );
  }
}

class _InMemoryStore extends SecureKeyStore {
  @override
  Future<KeyEnvelope?> loadEnvelope() async => null;
}

class _StubBioService extends BiometricService {
  _StubBioService(SecureKeyStore s, CryptoEngine c) : super(keyStore: s, crypto: c);
  @override
  Future<BiometricSupportStatus> checkSupport() async =>
      BiometricSupportStatus.unavailable;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);

  test('Database migrates safely from schema v1 to v2 preserving existing entries', () async {
    final raw = raw_sqlite.sqlite3.openInMemory();
    raw.execute('''
      CREATE TABLE entries (
        id TEXT NOT NULL PRIMARY KEY,
        entry_date TEXT NOT NULL,
        created_at_utc INTEGER NOT NULL,
        updated_at_utc INTEGER NOT NULL,
        title TEXT,
        body_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL,
        tags_json TEXT NOT NULL DEFAULT '[]',
        mood TEXT,
        template_id TEXT,
        revision INTEGER NOT NULL DEFAULT 1,
        base_cloud_revision TEXT,
        cloud_file_id TEXT,
        sync_state TEXT NOT NULL DEFAULT 'pending',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        deleted_at_utc INTEGER,
        attachment_ids_json TEXT NOT NULL DEFAULT '[]'
      );
      CREATE TABLE attachments (
        id TEXT NOT NULL PRIMARY KEY,
        entry_id TEXT NOT NULL,
        file_name TEXT NOT NULL,
        mime_type TEXT NOT NULL,
        byte_size INTEGER NOT NULL,
        width INTEGER NOT NULL,
        height INTEGER NOT NULL,
        local_relative_path TEXT NOT NULL,
        cloud_file_id TEXT,
        sync_state TEXT NOT NULL DEFAULT 'pending',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at_utc INTEGER NOT NULL
      );
      CREATE TABLE sync_conflicts (
        id TEXT NOT NULL PRIMARY KEY,
        entry_id TEXT NOT NULL,
        local_snapshot_json TEXT NOT NULL,
        remote_snapshot_json TEXT NOT NULL,
        detected_at_utc INTEGER NOT NULL,
        resolved INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE sync_queue_items (
        id TEXT NOT NULL PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at_utc INTEGER NOT NULL,
        next_retry_at_utc INTEGER
      );
      CREATE TABLE preferences (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL
      );
      PRAGMA user_version = 1;
    ''');
    final nowSec = DateTime.utc(2026, 5, 1).millisecondsSinceEpoch ~/ 1000;
    raw.execute(
      "INSERT INTO entries (id, entry_date, created_at_utc, updated_at_utc, title, body_delta_json, plain_text) "
      "VALUES ('v1-entry', '2026-05-01', $nowSec, $nowSec, 'Legacy V1 Note', '[{\"insert\":\"Kept safe\\n\"}]', 'Kept safe');",
    );

    final db = MemoirDatabase.forTesting(NativeDatabase.opened(raw));
    final journalRepo = JournalRepository(db);
    final goalRepo = GoalRepository(db);
    final occasionRepo = OccasionRepository(db);

    final preserved = await journalRepo.getEntryById('v1-entry');
    expect(preserved, isNotNull);
    expect(preserved!.title, 'Legacy V1 Note');
    expect(preserved.linkedGoalIds, isEmpty);
    expect(preserved.linkedOccasionIds, isEmpty);

    await goalRepo.createOrUpdateGoal(
      title: 'Post-upgrade Goal',
      startDate: '2026-11-29',
    );
    await occasionRepo.createOrUpdateOccasion(
      name: 'Post-upgrade Occasion',
      occasionDate: '2026-12-01',
    );
    expect((await goalRepo.getAllGoals()).length, 1);
    expect((await occasionRepo.getAllOccasions()).length, 1);
    await db.close();
  });

  test('GoalRepository CRUD, milestones auto-progress, pause/resume, and soft delete', () async {
    final db = MemoirDatabase.forTesting(NativeDatabase.memory());
    final repo = GoalRepository(db);

    final goal = await repo.createOrUpdateGoal(
      title: 'Read 24 books',
      startDate: '2026-01-01',
      targetDate: '2026-12-31',
      milestones: const [
        GoalMilestone(id: 'm1', title: '6 books'),
        GoalMilestone(id: 'm2', title: '12 books'),
      ],
      status: GoalStatus.inProgress,
      reminderEnabled: true,
    );
    expect(goal.effectiveProgress, 0);

    final afterOne = await repo.toggleMilestone(goal.id, 'm1');
    expect(afterOne!.effectiveProgress, 50);
    expect(afterOne.status, GoalStatus.inProgress);

    final afterTwo = await repo.toggleMilestone(goal.id, 'm2');
    expect(afterTwo!.effectiveProgress, 100);
    expect(afterTwo.status, GoalStatus.completed);

    final paused = await repo.createOrUpdateGoal(
      id: goal.id,
      title: goal.title,
      startDate: goal.startDate,
      status: GoalStatus.paused,
      progressPercent: 50,
    );
    expect(paused.status, GoalStatus.paused);

    await repo.softDeleteGoal(goal.id);
    expect(await repo.getAllGoals(), isEmpty);
    expect((await repo.getAllGoals(includeDeleted: true)).length, 1);
    await db.close();
  });

  test('OccasionItem yearly recurrence & Feb 29 clamping work accurately', () {
    final leapOcc = OccasionItem(
      id: 'occ-leap',
      name: 'Leap Birthday',
      occasionDate: '2024-02-29',
      occasionType: OccasionType.birthday,
      recurrence: OccasionRecurrence.yearly,
      reminderEnabled: true,
      reminderDaysBefore: 2,
      createdAtUtc: DateTime.utc(2024, 2, 29),
      updatedAtUtc: DateTime.utc(2024, 2, 29),
    );

    expect(leapOcc.occursOnDayKey('2025-02-28'), isTrue);
    expect(leapOcc.occursOnDayKey('2028-02-29'), isTrue);
    expect(leapOcc.occursOnDayKey('2023-02-28'), isFalse);

    final next2025 = leapOcc.nextOccurrenceOnOrAfter(DateTime(2025, 2, 1));
    expect(next2025, DateTime(2025, 2, 28));
    expect(leapOcc.isReminderActiveToday(DateTime(2025, 2, 26)), isTrue);
    expect(leapOcc.isReminderActiveToday(DateTime(2025, 2, 25)), isFalse);
  });

  test('JournalEntry category filters and Goal/Occasion linking match cleanly', () {
    final plainDiary = JournalEntry(
      id: 'e1',
      entryDate: '2026-11-01',
      createdAtUtc: DateTime.utc(2026, 11, 1),
      updatedAtUtc: DateTime.utc(2026, 11, 1),
      bodyDeltaJson: '[]',
      plainText: 'Quiet walk',
      tags: const ['Morning'],
    );
    final goalEntry = JournalEntry(
      id: 'e2',
      entryDate: '2026-11-02',
      createdAtUtc: DateTime.utc(2026, 11, 2),
      updatedAtUtc: DateTime.utc(2026, 11, 2),
      bodyDeltaJson: '[]',
      plainText: 'Milestone review',
      tags: const [EntryCategories.goals],
      linkedGoalIds: const ['g1'],
    );
    final reflectionEntry = JournalEntry(
      id: 'e3',
      entryDate: '2026-11-03',
      createdAtUtc: DateTime.utc(2026, 11, 3),
      updatedAtUtc: DateTime.utc(2026, 11, 3),
      bodyDeltaJson: '[]',
      plainText: 'Looking inward',
      tags: const [EntryCategories.reflections],
    );

    expect(plainDiary.matchesFilter(EntryFilter.all), isTrue);
    expect(plainDiary.matchesFilter(EntryFilter.diary), isTrue);
    expect(plainDiary.matchesFilter(EntryFilter.goals), isFalse);

    expect(goalEntry.matchesFilter(EntryFilter.goals), isTrue);
    expect(goalEntry.matchesFilter(EntryFilter.diary), isFalse);

    expect(reflectionEntry.matchesFilter(EntryFilter.reflections), isTrue);
  });

  test('Goals and Occasions sync encrypted with Drive and restore via v2 Backup', () async {
    final dirA = await Directory.systemTemp.createTemp('memoir_v2_a_');
    final dirB = await Directory.systemTemp.createTemp('memoir_v2_b_');
    try {
      final created = await crypto.createVault(password: 'memoir-2-test-pw');
      final cloud = _FakeDriveClient();

      final dbA = MemoirDatabase.forTesting(NativeDatabase.memory());
      final journalA = JournalRepository(dbA);
      final goalA = GoalRepository(dbA);
      final occA = OccasionRepository(dbA);
      final attA = AttachmentRepository(
        dbA,
        crypto,
        journalA,
        baseDirProvider: () async => dirA,
      );
      final syncA = SyncEngine(
        journalRepo: journalA,
        attachmentRepo: attA,
        crypto: crypto,
        goalRepo: goalA,
        occasionRepo: occA,
      );
      final backupA = BackupService(
        journalRepo: journalA,
        attachmentRepo: attA,
        crypto: crypto,
        goalRepo: goalA,
        occasionRepo: occA,
      );

      final savedGoal = await goalA.createOrUpdateGoal(
        title: 'SecretGoalTitleXYZ',
        startDate: '2026-11-29',
      );
      final savedOcc = await occA.createOrUpdateOccasion(
        name: 'SecretOccasionNameXYZ',
        occasionDate: '2026-12-25',
        recurrence: OccasionRecurrence.yearly,
      );

      final pushReport = await syncA.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect(pushReport.uploadedCount, 2);
      expect(cloud.fileNames, contains('goal_${savedGoal.id}.enc'));
      expect(cloud.fileNames, contains('occasion_${savedOcc.id}.enc'));
      expect(
        cloud.contentForName('goal_${savedGoal.id}.enc'),
        isNot(contains('SecretGoalTitleXYZ')),
      );

      final backupBytes = await backupA.exportEncryptedBackup(
        envelope: created.envelope,
        session: created.session,
      );
      expect(utf8.decode(backupBytes), isNot(contains('SecretOccasionNameXYZ')));

      // Sync down into device B
      final dbB = MemoirDatabase.forTesting(NativeDatabase.memory());
      final journalB = JournalRepository(dbB);
      final goalB = GoalRepository(dbB);
      final occB = OccasionRepository(dbB);
      final syncB = SyncEngine(
        journalRepo: journalB,
        attachmentRepo: AttachmentRepository(
          dbB,
          crypto,
          journalB,
          baseDirProvider: () async => dirB,
        ),
        crypto: crypto,
        goalRepo: goalB,
        occasionRepo: occB,
      );
      final pullReport = await syncB.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect(pullReport.downloadedCount, 2);
      expect((await goalB.getGoalById(savedGoal.id))?.title, 'SecretGoalTitleXYZ');
      expect((await occB.getOccasionById(savedOcc.id))?.name, 'SecretOccasionNameXYZ');

      // Also verify encrypted backup restore into fresh device C
      final dbC = MemoirDatabase.forTesting(NativeDatabase.memory());
      final journalC = JournalRepository(dbC);
      final goalC = GoalRepository(dbC);
      final occC = OccasionRepository(dbC);
      final backupC = BackupService(
        journalRepo: journalC,
        attachmentRepo: AttachmentRepository(
          dbC,
          crypto,
          journalC,
          baseDirProvider: () async => dirB,
        ),
        crypto: crypto,
        goalRepo: goalC,
        occasionRepo: occC,
      );
      final summary = await backupC.restoreEncryptedBackup(
        bytes: backupBytes,
        session: created.session,
      );
      expect(summary.importedGoals, 1);
      expect(summary.importedOccasions, 1);

      await dbA.close();
      await dbB.close();
      await dbC.close();
      created.session.dispose();
    } finally {
      await dirA.delete(recursive: true);
      await dirB.delete(recursive: true);
    }
  });

  testWidgets('Primary nav exposes 4 items, Settings is simplified, and Entries filters render', (
    tester,
  ) async {
    expect(MemoirNavTab.primaryTabs.map((e) => e.label).toList(), [
      'Home',
      'Entries',
      'Calendar',
      'Settings',
    ]);

    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = _InMemoryStore();
    final sampleGoal = GoalItem(
      id: 'g-ui-1',
      title: 'Finish Memoir 2.0',
      startDate: '2026-11-01',
      progressPercent: 80,
      status: GoalStatus.inProgress,
      createdAtUtc: DateTime.utc(2026, 11, 1),
      updatedAtUtc: DateTime.utc(2026, 11, 29),
    );
    final sampleOccasion = OccasionItem(
      id: 'o-ui-1',
      name: 'Release Anniversary',
      occasionDate: MemoirDateFormats.toDayKey(
        DateTime.now().add(const Duration(days: 3)),
      ),
      occasionType: OccasionType.celebration,
      recurrence: OccasionRecurrence.yearly,
      createdAtUtc: DateTime.utc(2026, 11, 1),
      updatedAtUtc: DateTime.utc(2026, 11, 29),
    );

    final container = ProviderContainer(
      overrides: [
        cryptoEngineProvider.overrideWithValue(crypto),
        secureKeyStoreProvider.overrideWithValue(store),
        biometricServiceProvider.overrideWithValue(_StubBioService(store, crypto)),
        activeEntriesProvider.overrideWithValue(
          const AsyncValue.data(<JournalEntry>[]),
        ),
        deletedEntriesProvider.overrideWithValue(
          const AsyncValue.data(<JournalEntry>[]),
        ),
        unresolvedConflictsProvider.overrideWithValue(
          const AsyncValue.data([]),
        ),
        activeGoalsProvider.overrideWithValue(AsyncValue.data([sampleGoal])),
        activeOccasionsProvider.overrideWithValue(
          AsyncValue.data([sampleOccasion]),
        ),
      ],
    );
    addTearDown(container.dispose);

    // 1. SettingsScreen simplification check
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(const AppSettings().occasionRemindersEnabled, isTrue);
    expect(const AppSettings().goalRemindersEnabled, isTrue);
    expect(find.text('Change password'), findsOneWidget);
    expect(
      find.text('Re-protects your master encryption key via Argon2id'),
      findsNothing,
    );
    expect(find.text('Occasion reminders'), findsOneWidget);
    expect(find.text('Goal target reminders'), findsOneWidget);
    expect(find.text('MEMOIR v2.0.0'), findsOneWidget);

    // 2. Entries (TimelineScreen) heading & filter chips
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: Scaffold(
            body: TimelineScreen(
              onOpenEntry: (_) {},
              onWriteNew: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your Entries'), findsOneWidget);
    for (final filter in EntryFilter.values) {
      expect(find.widgetWithText(EditorialChip, filter.label), findsOneWidget);
    }

    // 3. Home, Goals, Occasions, Calendar render cleanly
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: Scaffold(
            body: HomeScreen(
              onWriteNew: ({entryDate, useTemplate = false}) {},
              onOpenEntry: (_) {},
              onOpenCalendar: () {},
              onOpenSyncSettings: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('UPCOMING OCCASIONS'), findsOneWidget);
    expect(find.text('ACTIVE GOALS'), findsOneWidget);
    expect(find.text('Finish Memoir 2.0'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: const GoalsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your Goals'), findsOneWidget);
    expect(find.text('Finish Memoir 2.0'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: const OccasionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Occasions'), findsAtLeastNWidgets(1));
    expect(find.text('Release Anniversary'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.light(),
          home: Scaffold(
            body: CalendarScreen(
              onOpenEntry: (_) {},
              onWriteForDate: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Occasions'), findsNothing);
    expect(find.text('Agenda'), findsOneWidget);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    expect(find.text('Chronological Agenda'), findsNothing);
    expect(find.text('Manage Occasions'), findsOneWidget);
    expect(find.text('Manage Goals'), findsOneWidget);
  });
}
