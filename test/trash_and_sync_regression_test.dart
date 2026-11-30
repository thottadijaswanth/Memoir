import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_theme.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';
import 'package:memoir/core/widgets/memoir_scaffold.dart';
import 'package:memoir/data/database/memoir_database.dart';
import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/goal_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/data/repositories/occasion_repository.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/features/calendar/calendar_screen.dart';
import 'package:memoir/features/home/home_screen.dart';
import 'package:memoir/features/journal/timeline_screen.dart';
import 'package:memoir/features/settings/settings_screen.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/security/storage/secure_key_store.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';

class _CloudStub implements DriveCloudClient {
  final Map<String, ({String id, String name, String content, int rev})> files =
      {};
  int _seq = 1;

  List<String> get fileNames => files.values.map((e) => e.name).toList();

  @override
  Future<void> deleteFile(String fileId) async => files.remove(fileId);

  @override
  Future<String> downloadTextFile(String fileId) async => files[fileId]!.content;

  @override
  Future<List<CloudRecordDescriptor>> listAppDataFiles() async {
    return files.values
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
    final rev = (files[id]?.rev ?? 0) + 1;
    files[id] = (id: id, name: opaqueFileName, content: content, rev: rev);
    return CloudRecordDescriptor(
      fileId: id,
      name: opaqueFileName,
      revision: rev.toString(),
      modifiedTimeUtc: DateTime.now().toUtc(),
      appProperties: appProperties,
    );
  }
}

class _MemStore extends SecureKeyStore {
  @override
  Future<KeyEnvelope?> loadEnvelope() async => null;
}

class _NoBio extends BiometricService {
  _NoBio(SecureKeyStore s, CryptoEngine c) : super(keyStore: s, crypto: c);
  @override
  Future<BiometricSupportStatus> checkSupport() async =>
      BiometricSupportStatus.unavailable;
}

JournalEntry _makeEntry(String id, String title, {String date = '2026-11-29'}) {
  final now = DateTime.utc(2026, 11, 29, 12, 0);
  return JournalEntry(
    id: id,
    entryDate: date,
    createdAtUtc: now,
    updatedAtUtc: now,
    title: title,
    bodyDeltaJson: '[{"insert":"Body for $title\\n"}]',
    plainText: 'Body for $title',
  );
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);

  Future<
      ({
        MemoirDatabase db,
        JournalRepository journal,
        SyncEngine sync,
        BackupService backup,
        Directory dir,
      })>
      createDevice(String prefix) async {
    final dir = await Directory.systemTemp.createTemp(prefix);
    final db = MemoirDatabase.forTesting(NativeDatabase.memory());
    final journal = JournalRepository(db);
    final att = AttachmentRepository(
      db,
      crypto,
      journal,
      baseDirProvider: () async => dir,
    );
    final goals = GoalRepository(db);
    final occasions = OccasionRepository(db);
    final sync = SyncEngine(
      journalRepo: journal,
      attachmentRepo: att,
      crypto: crypto,
      goalRepo: goals,
      occasionRepo: occasions,
    );
    final backup = BackupService(
      journalRepo: journal,
      attachmentRepo: att,
      crypto: crypto,
      goalRepo: goals,
      occasionRepo: occasions,
    );
    return (db: db, journal: journal, sync: sync, backup: backup, dir: dir);
  }

  test('Delete locally, duplicate soft-delete events, repeated syncs, and Trash uniqueness', () async {
    final created = await crypto.createVault(password: 'trash-reg-123');
    final cloud = _CloudStub();
    final android = await createDevice('memoir_and_');
    try {
      await android.journal.saveLocalEntry(_makeEntry('e-1', 'Morning Walk'));
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );

      // Soft delete locally, then call softDeleteEntry a second time (duplicate deletion event)
      await android.journal.softDeleteEntry('e-1');
      await android.journal.softDeleteEntry('e-1');

      expect(await android.journal.getAllEntries(), isEmpty);
      final trashed = await android.journal.watchDeletedEntries().first;
      expect(trashed.length, 1);
      expect(trashed.first.id, 'e-1');

      // Sync repeatedly: must never duplicate Trash or resurrect into active entries
      for (var i = 0; i < 3; i++) {
        await android.sync.synchronize(
          driveClient: cloud,
          session: created.session,
          localEnvelope: created.envelope,
        );
      }

      expect(await android.journal.getAllEntries(), isEmpty);
      final trashedAfterSync = await android.journal.watchDeletedEntries().first;
      expect(trashedAfterSync.length, 1);
    } finally {
      await android.db.close();
      await android.dir.delete(recursive: true);
      created.session.dispose();
    }
  });

  test('Soft delete and Restore synchronize Android <-> Windows without duplicates', () async {
    final created = await crypto.createVault(password: 'trash-sync-123');
    final cloud = _CloudStub();
    final android = await createDevice('memoir_and_');
    final windows = await createDevice('memoir_win_');
    try {
      // Android writes e-1, Windows receives e-1
      await android.journal.saveLocalEntry(_makeEntry('e-1', 'Shared Thought'));
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect((await windows.journal.getAllEntries()).length, 1);

      // Delete on Android -> Windows receives soft delete
      await android.journal.softDeleteEntry('e-1');
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );

      expect(await windows.journal.getAllEntries(), isEmpty);
      expect((await windows.journal.watchDeletedEntries().first).length, 1);

      // Restore on Windows -> restores exact original entry without duplicate
      await windows.journal.restoreDeletedEntry('e-1');
      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );

      final andActive = await android.journal.getAllEntries();
      final winActive = await windows.journal.getAllEntries();
      expect(andActive.length, 1);
      expect(winActive.length, 1);
      expect(andActive.first.id, 'e-1');
      expect(await android.journal.watchDeletedEntries().first, isEmpty);
      expect(await windows.journal.watchDeletedEntries().first, isEmpty);
    } finally {
      await android.db.close();
      await windows.db.close();
      await android.dir.delete(recursive: true);
      await windows.dir.delete(recursive: true);
      created.session.dispose();
    }
  });

  test('Permanent deletion and Empty Trash propagate durable tombstones Android <-> Windows with zero resurrection', () async {
    final created = await crypto.createVault(password: 'tomb-reg-123');
    final cloud = _CloudStub();
    final android = await createDevice('memoir_and_');
    final windows = await createDevice('memoir_win_');
    try {
      await android.journal.saveLocalEntry(_makeEntry('e-perm-and', 'Delete On Android'));
      await android.journal.saveLocalEntry(_makeEntry('e-perm-win', 'Delete On Windows'));
      await android.journal.saveLocalEntry(_makeEntry('e-keep', 'Kept Entry'));
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect((await windows.journal.getAllEntries()).length, 3);

      // Export an old backup before permanent deletion to verify tombstone protects restore too
      final oldBackupBytes = await android.backup.exportEncryptedBackup(
        envelope: created.envelope,
        session: created.session,
      );

      // 1. Delete permanently on Android -> sync -> Windows removes it permanently
      await android.journal.softDeleteEntry('e-perm-and');
      await android.journal.permanentlyDeleteEntry('e-perm-and');
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect(cloud.fileNames, contains('tomb_entry_e-perm-and.enc'));
      expect(cloud.fileNames, isNot(contains('entry_e-perm-and.enc')));

      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      expect(await windows.journal.getEntryById('e-perm-and'), isNull);
      expect(await windows.journal.watchDeletedEntries().first, isEmpty);

      // 2. Empty Trash on Windows for e-perm-win -> sync -> Android removes it permanently
      await windows.journal.softDeleteEntry('e-perm-win');
      final emptied = await windows.journal.emptyTrash();
      expect(emptied, 1);
      await windows.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );
      await android.sync.synchronize(
        driveClient: cloud,
        session: created.session,
        localEnvelope: created.envelope,
      );

      expect(await android.journal.getEntryById('e-perm-win'), isNull);
      expect(await android.journal.watchDeletedEntries().first, isEmpty);

      // 3. Repeated syncs & restoring old backup never resurrect tombstoned entries
      for (var i = 0; i < 3; i++) {
        await android.sync.synchronize(
          driveClient: cloud,
          session: created.session,
          localEnvelope: created.envelope,
        );
        await windows.sync.synchronize(
          driveClient: cloud,
          session: created.session,
          localEnvelope: created.envelope,
        );
      }
      await android.backup.restoreEncryptedBackup(
        bytes: oldBackupBytes,
        session: created.session,
      );

      final remainingAnd = await android.journal.getAllEntries(includeDeleted: true);
      final remainingWin = await windows.journal.getAllEntries(includeDeleted: true);
      expect(remainingAnd.map((e) => e.id).toList(), ['e-keep']);
      expect(remainingWin.map((e) => e.id).toList(), ['e-keep']);
    } finally {
      await android.db.close();
      await windows.db.close();
      await android.dir.delete(recursive: true);
      await windows.dir.delete(recursive: true);
      created.session.dispose();
    }
  });

  testWidgets('Android phone width renders "Your Entries" on one line without overflow, and Trash menu works', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = _MemStore();
    final trashedEntry = _makeEntry('t-1', 'Trashed Entry Title').copyWith(
      isDeleted: true,
      deletedAtUtc: DateTime.utc(2026, 11, 29),
    );
    final activeEntry = _makeEntry('a-1', 'Active Entry Title');

    final container = ProviderContainer(
      overrides: [
        cryptoEngineProvider.overrideWithValue(crypto),
        secureKeyStoreProvider.overrideWithValue(store),
        biometricServiceProvider.overrideWithValue(_NoBio(store, crypto)),
        activeEntriesProvider.overrideWithValue(AsyncValue.data([activeEntry])),
        deletedEntriesProvider.overrideWithValue(AsyncValue.data([trashedEntry])),
        unresolvedConflictsProvider.overrideWithValue(const AsyncValue.data([])),
        activeGoalsProvider.overrideWithValue(const AsyncValue.data(<GoalItem>[])),
        activeOccasionsProvider.overrideWithValue(
          const AsyncValue.data(<OccasionItem>[]),
        ),
      ],
    );
    addTearDown(container.dispose);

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

    final titleFinder = find.text('Your Entries');
    expect(titleFinder, findsOneWidget);
    final titleRect = tester.getRect(titleFinder);
    // Single-line 25pt title height must stay well below 60px (vertical letter wrap would be > 250px!)
    expect(titleRect.height, lessThan(60));
    expect(titleRect.width, greaterThan(120));

    // Trash is moved into the overflow menu rather than crowding the header row.
    expect(find.text('Trash (1)'), findsNothing);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Trash (1)'), findsOneWidget);

    await tester.tap(find.text('Trash (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Empty Trash'), findsOneWidget);
    expect(find.text('Trashed Entry Title'), findsOneWidget);
  });

  testWidgets('Home adapts cleanly on Android and Windows, and Calendar Agenda omits separate Recent Diary Entries section', (
    tester,
  ) async {
    final store = _MemStore();
    final sampleEntry = _makeEntry('e-ag-1', 'Single Agenda Entry');
    final sampleGoal = GoalItem(
      id: 'g-ag-1',
      title: 'Finish Release',
      startDate: '2026-11-01',
      targetDate: '2026-12-10',
      progressPercent: 75,
      status: GoalStatus.inProgress,
      createdAtUtc: DateTime.utc(2026, 11, 1),
      updatedAtUtc: DateTime.utc(2026, 11, 29),
    );
    final sampleOccasion = OccasionItem(
      id: 'o-ag-1',
      name: 'Winter Milestone',
      occasionDate: '2026-12-05',
      createdAtUtc: DateTime.utc(2026, 11, 1),
      updatedAtUtc: DateTime.utc(2026, 11, 29),
    );

    final container = ProviderContainer(
      overrides: [
        cryptoEngineProvider.overrideWithValue(crypto),
        secureKeyStoreProvider.overrideWithValue(store),
        biometricServiceProvider.overrideWithValue(_NoBio(store, crypto)),
        activeEntriesProvider.overrideWithValue(AsyncValue.data([sampleEntry])),
        deletedEntriesProvider.overrideWithValue(
          const AsyncValue.data(<JournalEntry>[]),
        ),
        unresolvedConflictsProvider.overrideWithValue(const AsyncValue.data([])),
        activeGoalsProvider.overrideWithValue(AsyncValue.data([sampleGoal])),
        activeOccasionsProvider.overrideWithValue(
          AsyncValue.data([sampleOccasion]),
        ),
      ],
    );
    addTearDown(container.dispose);

    // 1. Mobile width (390x844) Home
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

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
    expect(find.text('Single Agenda Entry'), findsOneWidget);

    // 2. Desktop Windows width (1280x820) Home
    tester.view.physicalSize = const Size(1280, 820);
    await tester.pumpAndSettle();
    expect(find.text('Finish Release'), findsOneWidget);
    expect(find.text('Winter Milestone'), findsOneWidget);

    // 3. Calendar Agenda: only Manage Occasions & Manage Goals (no Today, no Chronological Agenda, no entries)
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.dark(),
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
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsNothing);
    expect(find.text('Chronological Agenda'), findsNothing);
    expect(find.text('RECENT DIARY ENTRIES'), findsNothing);
    expect(find.text('Single Agenda Entry'), findsNothing);
    expect(find.text('Manage Occasions'), findsOneWidget);
    expect(find.text('Manage Goals'), findsOneWidget);
  });

  testWidgets('Final polish: Android dark Settings layout, Google email stacking, removed Entries subtitle, and Logo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = _MemStore();
    final container = ProviderContainer(
      overrides: [
        cryptoEngineProvider.overrideWithValue(crypto),
        secureKeyStoreProvider.overrideWithValue(store),
        biometricServiceProvider.overrideWithValue(_NoBio(store, crypto)),
        activeEntriesProvider.overrideWithValue(
          const AsyncValue.data(<JournalEntry>[]),
        ),
        deletedEntriesProvider.overrideWithValue(
          const AsyncValue.data(<JournalEntry>[]),
        ),
        unresolvedConflictsProvider.overrideWithValue(const AsyncValue.data([])),
        activeGoalsProvider.overrideWithValue(const AsyncValue.data(<GoalItem>[])),
        activeOccasionsProvider.overrideWithValue(
          const AsyncValue.data(<OccasionItem>[]),
        ),
        syncControllerProvider.overrideWith(
          () => _ConnectedSyncStub('jaswanth.journal.test@gmail.com'),
        ),
      ],
    );
    addTearDown(container.dispose);

    // 1. Entries subtitle removed on Android & Windows
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.dark(isAndroid: true)
              .copyWith(platform: TargetPlatform.android),
          home: MemoirScaffold(
            currentTab: MemoirNavTab.entries,
            onSelectTab: (_) {},
            onNewEntry: () {},
            child: TimelineScreen(
              onOpenEntry: (_) {},
              onWriteNew: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Chronological pages across reflections, milestones, and goals.'),
      findsNothing,
    );

    // 2. Narrow Android Dark Settings: Theme single-line + Google email single-line with buttons below
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: MemoirTheme.dark(isAndroid: true)
              .copyWith(platform: TargetPlatform.android),
          home: const Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final themeRect = tester.getRect(find.text('Theme'));
    expect(themeRect.height, lessThan(36));

    final emailFinder = find.text('jaswanth.journal.test@gmail.com');
    expect(emailFinder, findsOneWidget);
    final emailRect = tester.getRect(emailFinder);
    expect(emailRect.width, greaterThan(220));
    expect(emailRect.height, lessThan(60));
    final syncBtnRect = tester.getRect(find.text('Sync now'));
    expect(syncBtnRect.top, greaterThanOrEqualTo(emailRect.bottom));

    // 3. Logo renders in both Light & Dark themes
    await tester.pumpWidget(
      MaterialApp(
        theme: MemoirTheme.light(),
        home: const Scaffold(body: Center(child: MemoirLogo(size: 52))),
      ),
    );
    await tester.pump();
    expect(find.byType(MemoirLogo), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: MemoirTheme.dark(isAndroid: true),
        home: const Scaffold(body: Center(child: MemoirLogo(size: 52))),
      ),
    );
    await tester.pump();
    expect(find.byType(MemoirLogo), findsOneWidget);
  });
}

class _ConnectedSyncStub extends SyncController {
  _ConnectedSyncStub(this._email);
  final String _email;

  @override
  SyncStatusState build() => SyncStatusState(
    status: SyncOverallStatus.synced,
    connectedEmail: _email,
    lastSyncedAtUtc: DateTime.now().toUtc(),
  );
}
