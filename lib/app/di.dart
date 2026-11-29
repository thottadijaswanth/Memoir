import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memoir/data/database/memoir_database.dart' hide SyncConflict;
import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/data/repositories/settings_repository.dart';
import 'package:memoir/domain/models/app_settings.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/sync_conflict.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:memoir/sync/oauth/google_auth_service.dart';

/// Opens the SQLite3MultipleCiphers database using the unlocked session's HKDF database key.
/// Automatically closes the database handle whenever the vault locks or disposes.
final databaseProvider = Provider<MemoirDatabase?>((ref) {
  final session = ref.watch(vaultProvider.select((s) => s.session));
  if (session == null || session.isDisposed) return null;

  final db = MemoirDatabase.openEncrypted(
    pragmaHexKey: session.databasePragmaHexKey,
  );
  ref.onDispose(() {
    db.close();
  });
  return db;
});

final journalRepositoryProvider = Provider<JournalRepository?>((ref) {
  final db = ref.watch(databaseProvider);
  if (db == null) return null;
  return JournalRepository(db);
});

final attachmentRepositoryProvider = Provider<AttachmentRepository?>((ref) {
  final db = ref.watch(databaseProvider);
  final journalRepo = ref.watch(journalRepositoryProvider);
  if (db == null || journalRepo == null) return null;
  return AttachmentRepository(db, ref.watch(cryptoEngineProvider), journalRepo);
});

final settingsRepositoryProvider = Provider<SettingsRepository?>((ref) {
  final db = ref.watch(databaseProvider);
  if (db == null) return null;
  return SettingsRepository(db);
});

final backupServiceProvider = Provider<BackupService?>((ref) {
  final journalRepo = ref.watch(journalRepositoryProvider);
  final attRepo = ref.watch(attachmentRepositoryProvider);
  if (journalRepo == null || attRepo == null) return null;
  return BackupService(
    journalRepo: journalRepo,
    attachmentRepo: attRepo,
    crypto: ref.watch(cryptoEngineProvider),
  );
});

final googleAuthServiceProvider = Provider<GoogleAuthService>(
  (ref) => PlatformGoogleAuthService(ref.watch(secureKeyStoreProvider)),
);

final syncEngineProvider = Provider<SyncEngine?>((ref) {
  final journalRepo = ref.watch(journalRepositoryProvider);
  final attRepo = ref.watch(attachmentRepositoryProvider);
  if (journalRepo == null || attRepo == null) return null;
  return SyncEngine(
    journalRepo: journalRepo,
    attachmentRepo: attRepo,
    crypto: ref.watch(cryptoEngineProvider),
  );
});

final activeEntriesProvider = StreamProvider<List<JournalEntry>>((ref) {
  final repo = ref.watch(journalRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchActiveEntries();
});

final deletedEntriesProvider = StreamProvider<List<JournalEntry>>((ref) {
  final repo = ref.watch(journalRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchDeletedEntries();
});

final unresolvedConflictsProvider = StreamProvider<List<SyncConflict>>((ref) {
  final repo = ref.watch(journalRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchUnresolvedConflicts();
});

final appSettingsProvider =
    NotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );

class AppSettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final repo = ref.watch(settingsRepositoryProvider);
    if (repo != null) {
      Future.microtask(() async {
        final loaded = await repo.load();
        state = loaded;
      });
    }
    return const AppSettings();
  }

  Future<void> update(AppSettings Function(AppSettings current) transform) async {
    final next = transform(state);
    state = next;
    final repo = ref.read(settingsRepositoryProvider);
    if (repo != null) {
      await repo.save(next);
    }
  }
}

class SyncStatusState {
  const SyncStatusState({
    required this.status,
    this.connectedEmail,
    this.lastSyncedAtUtc,
    this.pendingCount = 0,
    this.conflictCount = 0,
    this.errorMessage,
    this.isOnline = true,
  });

  final SyncOverallStatus status;
  final String? connectedEmail;
  final DateTime? lastSyncedAtUtc;
  final int pendingCount;
  final int conflictCount;
  final String? errorMessage;
  final bool isOnline;

  SyncStatusState copyWith({
    SyncOverallStatus? status,
    String? connectedEmail,
    bool clearConnectedEmail = false,
    DateTime? lastSyncedAtUtc,
    int? pendingCount,
    int? conflictCount,
    String? errorMessage,
    bool clearError = false,
    bool? isOnline,
  }) {
    return SyncStatusState(
      status: status ?? this.status,
      connectedEmail: clearConnectedEmail
          ? null
          : (connectedEmail ?? this.connectedEmail),
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      pendingCount: pendingCount ?? this.pendingCount,
      conflictCount: conflictCount ?? this.conflictCount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isOnline: isOnline ?? this.isOnline,
    );
  }
}

final syncControllerProvider =
    NotifierProvider<SyncController, SyncStatusState>(SyncController.new);

/// Orchestrates Google OAuth state, connectivity awareness, debounced sync, and conflict status.
class SyncController extends Notifier<SyncStatusState> {
  Timer? _debounceTimer;
  Timer? _periodicTimer;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  bool _syncInFlight = false;

  @override
  SyncStatusState build() {
    final session = ref.watch(vaultProvider.select((s) => s.session));
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _periodicTimer?.cancel();
      _connSub?.cancel();
    });

    if (session == null) {
      return const SyncStatusState(status: SyncOverallStatus.disconnected);
    }

    Future.microtask(_initWhenUnlocked);
    return const SyncStatusState(status: SyncOverallStatus.disconnected);
  }

  Future<void> _initWhenUnlocked() async {
    final auth = ref.read(googleAuthServiceProvider);
    final settingsRepo = ref.read(settingsRepositoryProvider);
    final journalRepo = ref.read(journalRepositoryProvider);
    if (settingsRepo == null || journalRepo == null) return;

    final settings = await settingsRepo.load();
    final account = await auth.currentAccount();
    final pending = await journalRepo.getPendingQueueCount();
    final conn = await Connectivity().checkConnectivity();
    final online = !conn.contains(ConnectivityResult.none);

    final email = account?.email ?? settings.connectedGoogleEmail;
    state = state.copyWith(
      connectedEmail: email,
      lastSyncedAtUtc: settings.lastSyncedAtUtc,
      pendingCount: pending,
      isOnline: online,
      status: email == null
          ? SyncOverallStatus.disconnected
          : !online
              ? SyncOverallStatus.offline
              : pending > 0
                  ? SyncOverallStatus.pending
                  : SyncOverallStatus.synced,
    );

    _connSub?.cancel();
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      final nowOnline = !results.contains(ConnectivityResult.none);
      final wasOffline = !state.isOnline;
      state = state.copyWith(isOnline: nowOnline);
      if (!nowOnline && state.connectedEmail != null) {
        state = state.copyWith(status: SyncOverallStatus.offline);
      } else if (wasOffline && nowOnline && state.connectedEmail != null) {
        syncNow();
      }
    });

    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (state.connectedEmail != null && state.isOnline) {
        syncNow();
      }
    });

    if (email != null && online) {
      await syncNow();
    }
  }

  /// Schedules a debounced background sync after a local entry save.
  void scheduleDebouncedSync() {
    Future.microtask(_refreshPendingCount);
    if (state.connectedEmail == null) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 6), () {
      if (state.isOnline) {
        syncNow();
      } else {
        state = state.copyWith(status: SyncOverallStatus.offline);
      }
    });
  }

  Future<void> _refreshPendingCount() async {
    final repo = ref.read(journalRepositoryProvider);
    if (repo == null) return;
    final pending = await repo.getPendingQueueCount();
    state = state.copyWith(
      pendingCount: pending,
      status: state.connectedEmail == null
          ? SyncOverallStatus.disconnected
          : !state.isOnline
              ? SyncOverallStatus.offline
              : pending > 0 && state.status != SyncOverallStatus.syncing
                  ? SyncOverallStatus.pending
                  : state.status,
    );
  }

  Future<String?> connectGoogleAccount() async {
    final auth = ref.read(googleAuthServiceProvider);
    try {
      final identity = await auth.signIn();
      await ref.read(appSettingsProvider.notifier).update(
            (s) => s.copyWith(
              connectedGoogleEmail: identity.email,
              clearLastSyncError: true,
            ),
          );
      state = state.copyWith(
        connectedEmail: identity.email,
        status: state.isOnline
            ? SyncOverallStatus.pending
            : SyncOverallStatus.offline,
        clearError: true,
      );
      if (state.isOnline) {
        await syncNow(interactiveAuth: true);
      }
      return null;
    } on OAuthConfigurationException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not connect Google account. Please try again.';
    }
  }

  Future<void> disconnectGoogleAccount() async {
    _debounceTimer?.cancel();
    final auth = ref.read(googleAuthServiceProvider);
    await auth.signOut();
    await ref.read(appSettingsProvider.notifier).update(
          (s) => s.copyWith(
            clearConnectedGoogleEmail: true,
            clearLastSyncError: true,
          ),
        );
    state = state.copyWith(
      clearConnectedEmail: true,
      status: SyncOverallStatus.disconnected,
      clearError: true,
    );
  }

  Future<void> syncNow({bool interactiveAuth = false}) async {
    if (_syncInFlight) return;
    final vault = ref.read(vaultProvider);
    final session = vault.session;
    final envelope = vault.envelope;
    final engine = ref.read(syncEngineProvider);
    final journalRepo = ref.read(journalRepositoryProvider);
    final auth = ref.read(googleAuthServiceProvider);

    if (session == null ||
        envelope == null ||
        engine == null ||
        journalRepo == null ||
        state.connectedEmail == null) {
      return;
    }

    if (!state.isOnline) {
      state = state.copyWith(status: SyncOverallStatus.offline);
      return;
    }

    _syncInFlight = true;
    state = state.copyWith(status: SyncOverallStatus.syncing, clearError: true);

    try {
      final httpClient = await auth.createAuthenticatedHttpClient(
        interactive: interactiveAuth,
      );
      if (httpClient == null) {
        state = state.copyWith(
          status: SyncOverallStatus.failed,
          errorMessage: 'Google session expired. Reconnect your account in Settings.',
        );
        return;
      }

      try {
        final driveClient = GoogleDriveAppDataClient(httpClient);
        final report = await engine.synchronize(
          driveClient: driveClient,
          session: session,
          localEnvelope: envelope,
        );
        final pending = await journalRepo.getPendingQueueCount();
        final now = DateTime.now().toUtc();

        await ref.read(appSettingsProvider.notifier).update(
              (s) => s.copyWith(
                lastSyncedAtUtc: now,
                clearLastSyncError: true,
              ),
            );

        state = state.copyWith(
          lastSyncedAtUtc: now,
          pendingCount: pending,
          conflictCount: report.conflictCount,
          status: report.conflictCount > 0
              ? SyncOverallStatus.conflict
              : pending > 0
                  ? SyncOverallStatus.pending
                  : SyncOverallStatus.synced,
        );
      } finally {
        httpClient.close();
      }
    } catch (e) {
      final msg = 'Sync paused: check connection or Google authorization.';
      await ref.read(appSettingsProvider.notifier).update(
            (s) => s.copyWith(lastSyncError: msg),
          );
      state = state.copyWith(
        status: SyncOverallStatus.failed,
        errorMessage: msg,
      );
    } finally {
      _syncInFlight = false;
    }
  }
}
