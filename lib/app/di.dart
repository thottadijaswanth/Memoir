import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:memoir/data/database/memoir_database.dart' hide SyncConflict;
import 'package:memoir/data/repositories/attachment_repository.dart';
import 'package:memoir/data/repositories/goal_repository.dart';
import 'package:memoir/data/repositories/journal_repository.dart';
import 'package:memoir/data/repositories/occasion_repository.dart';
import 'package:memoir/data/repositories/settings_repository.dart';
import 'package:memoir/domain/models/app_settings.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/domain/models/sync_conflict.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:memoir/sync/oauth/google_auth_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

final goalRepositoryProvider = Provider<GoalRepository?>((ref) {
  final db = ref.watch(databaseProvider);
  if (db == null) return null;
  return GoalRepository(db);
});

final occasionRepositoryProvider = Provider<OccasionRepository?>((ref) {
  final db = ref.watch(databaseProvider);
  if (db == null) return null;
  return OccasionRepository(db);
});

final backupServiceProvider = Provider<BackupService?>((ref) {
  final journalRepo = ref.watch(journalRepositoryProvider);
  final attRepo = ref.watch(attachmentRepositoryProvider);
  if (journalRepo == null || attRepo == null) return null;
  return BackupService(
    journalRepo: journalRepo,
    attachmentRepo: attRepo,
    crypto: ref.watch(cryptoEngineProvider),
    goalRepo: ref.watch(goalRepositoryProvider),
    occasionRepo: ref.watch(occasionRepositoryProvider),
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
    goalRepo: ref.watch(goalRepositoryProvider),
    occasionRepo: ref.watch(occasionRepositoryProvider),
  );
});

final activeEntriesProvider = StreamProvider<List<JournalEntry>>((ref) {
  final repo = ref.watch(journalRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchActiveEntries();
});

final activeGoalsProvider = StreamProvider<List<GoalItem>>((ref) {
  final repo = ref.watch(goalRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchActiveGoals();
});

final activeOccasionsProvider = StreamProvider<List<OccasionItem>>((ref) {
  final repo = ref.watch(occasionRepositoryProvider);
  if (repo == null) return const Stream.empty();
  return repo.watchActiveOccasions();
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
    this.mismatchRemoteEnvelope,
    this.isOnline = true,
  });

  final SyncOverallStatus status;
  final String? connectedEmail;
  final DateTime? lastSyncedAtUtc;
  final int pendingCount;
  final int conflictCount;
  final String? errorMessage;
  final KeyEnvelope? mismatchRemoteEnvelope;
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
    KeyEnvelope? mismatchRemoteEnvelope,
    bool clearMismatchEnvelope = false,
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
      mismatchRemoteEnvelope: clearMismatchEnvelope
          ? null
          : (mismatchRemoteEnvelope ?? this.mismatchRemoteEnvelope),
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
    } on GoogleSignInException catch (e) {
      return _formatGoogleSignInError(e);
    } catch (e) {
      if (Platform.isWindows) {
        return 'Could not connect Google account: ${e.toString()}';
      }
      return 'Could not connect Google account. Verify network connectivity and Google Play Services.';
    }
  }

  String _formatGoogleSignInError(GoogleSignInException e) {
    return switch (e.code) {
      GoogleSignInExceptionCode.canceled => 'Google sign-in was cancelled.',
      GoogleSignInExceptionCode.interrupted =>
        'Google sign-in was interrupted. Please try again.',
      GoogleSignInExceptionCode.clientConfigurationError ||
      GoogleSignInExceptionCode.providerConfigurationError =>
        'Google OAuth configuration error (${e.description ?? e.code.name}). Verify package app.memoir.journal, signing SHA-1, and OAuth consent test users in Google Cloud.',
      GoogleSignInExceptionCode.uiUnavailable =>
        'Unable to display Google sign-in prompt right now.',
      _ =>
        'Google sign-in failed: ${e.description ?? e.code.name}.',
    };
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
      clearMismatchEnvelope: true,
      status: SyncOverallStatus.disconnected,
      clearError: true,
    );
  }

  /// Links a device with a mismatched local vault to the existing Google Drive vault
  /// without destroying locally created entries or attachments.
  Future<String?> linkMismatchWithRemoteVault({
    required KeyEnvelope remoteEnvelope,
    required String secret,
    required bool isRecoveryKey,
    String? localDevicePassword,
  }) async {
    final vault = ref.read(vaultProvider);
    final oldSession = vault.session;
    final oldDb = ref.read(databaseProvider);
    final oldJournalRepo = ref.read(journalRepositoryProvider);
    final oldAttRepo = ref.read(attachmentRepositoryProvider);
    final crypto = ref.read(cryptoEngineProvider);
    if (oldSession == null ||
        oldDb == null ||
        oldJournalRepo == null ||
        oldAttRepo == null) {
      return 'Unlock your vault before linking.';
    }

    late final ({KeyEnvelope localEnvelope, VaultSession session}) linked;
    try {
      linked = await crypto.linkRemoteEnvelope(
        remoteEnvelope: remoteEnvelope,
        secret: secret,
        isRecoveryKey: isRecoveryKey,
        localDevicePassword: localDevicePassword,
      );
    } on VaultCryptoException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not unwrap Google Drive vault.';
    }

    final newSession = linked.session;
    try {
      // Snapshot local entries, goals, occasions & decrypted attachment bytes under oldSession before closing DB.
      final localEntries = await oldJournalRepo.getAllEntries(includeDeleted: true);
      final oldGoalRepo = ref.read(goalRepositoryProvider);
      final oldOccRepo = ref.read(occasionRepositoryProvider);
      final localGoals = oldGoalRepo != null
          ? await oldGoalRepo.getAllGoals(includeDeleted: true)
          : const <GoalItem>[];
      final localOccasions = oldOccRepo != null
          ? await oldOccRepo.getAllOccasions(includeDeleted: true)
          : const <OccasionItem>[];
      final localAttachments =
          await oldAttRepo.getAllAttachments(includeDeleted: true);
      final decryptedAttBytes = <String, Uint8List>{};
      for (final att in localAttachments) {
        if (!att.isDeleted) {
          final bytes = await oldAttRepo.decryptAttachmentBytes(
            attachment: att,
            session: oldSession,
          );
          if (bytes != null) {
            decryptedAttBytes[att.id] = bytes;
          }
        }
      }
      final currentSettings = ref.read(appSettingsProvider);

      await oldDb.close();

      final supportDir = await getApplicationSupportDirectory();
      final dbFile = File(p.join(supportDir.path, 'memoir_vault.sqlite'));
      final backupFile =
          File(p.join(supportDir.path, 'memoir_vault_premigrate.sqlite.bak'));
      if (await dbFile.exists()) {
        if (await backupFile.exists()) await backupFile.delete();
        await dbFile.rename(backupFile.path);
      }

      try {
        final newDb = MemoirDatabase.openEncrypted(
          pragmaHexKey: newSession.databasePragmaHexKey,
          customFile: dbFile,
        );
        final newJournalRepo = JournalRepository(newDb);
        final newAttRepo = AttachmentRepository(newDb, crypto, newJournalRepo);
        final newSettingsRepo = SettingsRepository(newDb);
        final newGoalRepo = GoalRepository(newDb);
        final newOccRepo = OccasionRepository(newDb);

        await newSettingsRepo.save(
          currentSettings.copyWith(clearLastSyncError: true),
        );

        for (final entry in localEntries) {
          await newJournalRepo.saveLocalEntry(
            entry.copyWith(
              clearBaseCloudRevision: true,
              syncState: EntrySyncState.pending,
            ),
          );
        }

        for (final goal in localGoals) {
          await newGoalRepo.createOrUpdateGoal(
            id: goal.id,
            title: goal.title,
            description: goal.description,
            startDate: goal.startDate,
            targetDate: goal.targetDate,
            progressPercent: goal.progressPercent,
            milestones: goal.milestones,
            status: goal.status,
            reminderEnabled: goal.reminderEnabled,
          );
        }

        for (final occ in localOccasions) {
          await newOccRepo.createOrUpdateOccasion(
            id: occ.id,
            name: occ.name,
            occasionDate: occ.occasionDate,
            occasionType: occ.occasionType,
            description: occ.description,
            recurrence: occ.recurrence,
            reminderEnabled: occ.reminderEnabled,
            reminderDaysBefore: occ.reminderDaysBefore,
          );
        }

        for (final att in localAttachments) {
          final clearBytes = decryptedAttBytes[att.id];
          if (clearBytes != null) {
            final reEncrypted = await crypto.encryptBytes(
              plaintext: clearBytes,
              key: newSession.masterKey,
              aad: utf8.encode('memoir:attachment:${att.id}'),
            );
            await newAttRepo.saveEncryptedBlobFromSync(
              attachment: att.copyWith(syncState: EntrySyncState.pending),
              encryptedPayloadJson: reEncrypted.toJsonString(),
            );
            await newJournalRepo.enqueueSync(
              entityType: 'attachment',
              entityId: att.id,
              operation: 'upsert',
            );
          }
        }
        await newDb.close();
        if (await backupFile.exists()) await backupFile.delete();
      } catch (e) {
        if (await dbFile.exists()) await dbFile.delete();
        if (await backupFile.exists()) await backupFile.rename(dbFile.path);
        rethrow;
      }

      await ref.read(vaultProvider.notifier).switchToLinkedVault(
            localEnvelope: linked.localEnvelope,
            newSession: newSession,
          );
      state = state.copyWith(
        clearMismatchEnvelope: true,
        status: SyncOverallStatus.pending,
        clearError: true,
      );
      await syncNow();
      return null;
    } catch (_) {
      newSession.dispose();
      return 'Failed to migrate local vault safely. Existing entries were preserved.';
    }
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
          clearMismatchEnvelope: true,
          status: report.conflictCount > 0
              ? SyncOverallStatus.conflict
              : pending > 0
                  ? SyncOverallStatus.pending
                  : SyncOverallStatus.synced,
        );
      } finally {
        httpClient.close();
      }
    } on VaultMismatchException catch (e) {
      const msg =
          'This Google Drive already holds an encrypted MEMOIR vault from another device. Unlock and link it in Settings.';
      await ref.read(appSettingsProvider.notifier).update(
            (s) => s.copyWith(lastSyncError: msg),
          );
      state = state.copyWith(
        status: SyncOverallStatus.vaultMismatch,
        mismatchRemoteEnvelope: e.remoteEnvelope,
        errorMessage: msg,
      );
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
