import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/security/storage/secure_key_store.dart';

enum VaultStatus { loading, needsSetup, locked, unlocked }

class VaultState {
  const VaultState({
    required this.status,
    this.envelope,
    this.session,
    this.biometricEnabled = false,
    this.biometricSupport = BiometricSupportStatus.unavailable,
    this.autoLockMinutes = 5,
    this.themeMode = ThemeMode.dark,
    this.busy = false,
    this.errorMessage,
  });

  final VaultStatus status;
  final KeyEnvelope? envelope;
  final VaultSession? session;
  final bool biometricEnabled;
  final BiometricSupportStatus biometricSupport;
  final int autoLockMinutes;
  final ThemeMode themeMode;
  final bool busy;
  final String? errorMessage;

  VaultState copyWith({
    VaultStatus? status,
    KeyEnvelope? envelope,
    VaultSession? session,
    bool clearSession = false,
    bool? biometricEnabled,
    BiometricSupportStatus? biometricSupport,
    int? autoLockMinutes,
    ThemeMode? themeMode,
    bool? busy,
    String? errorMessage,
    bool clearError = false,
  }) {
    return VaultState(
      status: status ?? this.status,
      envelope: envelope ?? this.envelope,
      session: clearSession ? null : (session ?? this.session),
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      biometricSupport: biometricSupport ?? this.biometricSupport,
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      themeMode: themeMode ?? this.themeMode,
      busy: busy ?? this.busy,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final cryptoEngineProvider = Provider<CryptoEngine>((ref) => CryptoEngine());

final secureKeyStoreProvider = Provider<SecureKeyStore>(
  (ref) => SecureKeyStore(),
);

final biometricServiceProvider = Provider<BiometricService>(
  (ref) => BiometricService(
    keyStore: ref.watch(secureKeyStoreProvider),
    crypto: ref.watch(cryptoEngineProvider),
  ),
);

final vaultProvider = NotifierProvider<VaultController, VaultState>(
  VaultController.new,
);

/// Controls vault lifecycle, authentication, key wrapping, and auto-lock timing.
class VaultController extends Notifier<VaultState> {
  DateTime? _backgroundedAt;
  Timer? _inactivityTimer;
  VaultSession? _activeSession;
  Future<void> Function()? onBeforeLock;

  CryptoEngine get _crypto => ref.read(cryptoEngineProvider);
  SecureKeyStore get _store => ref.read(secureKeyStoreProvider);
  BiometricService get _biometrics => ref.read(biometricServiceProvider);

  void _setSession(VaultSession? next) {
    if (!identical(_activeSession, next)) {
      _activeSession?.dispose();
      _activeSession = next;
    }
  }

  @override
  VaultState build() {
    ref.onDispose(() {
      _inactivityTimer?.cancel();
      _activeSession?.dispose();
      _activeSession = null;
    });
    Future.microtask(_initialize);
    return const VaultState(status: VaultStatus.loading);
  }

  Future<void> _initialize() async {
    final envelope = await _store.loadEnvelope();
    final autoLock = await _store.loadAutoLockMinutes();
    final themeRaw = await _store.loadThemeMode();
    final bioSupport = await _biometrics.checkSupport();
    final bioEnabled = await _biometrics.isEnabled();

    state = state.copyWith(
      status: envelope == null ? VaultStatus.needsSetup : VaultStatus.locked,
      envelope: envelope,
      autoLockMinutes: autoLock,
      themeMode: _parseTheme(themeRaw),
      biometricSupport: bioSupport,
      biometricEnabled: bioEnabled && bioSupport == BiometricSupportStatus.available,
    );
  }

  Future<String?> createNewVault(String password) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final created = await _crypto.createVault(password: password);
      await _store.saveEnvelope(created.envelope);
      _setSession(created.session);
      state = state.copyWith(
        status: VaultStatus.unlocked,
        envelope: created.envelope,
        session: created.session,
        busy: false,
      );
      _resetInactivityTimer();
      return created.recoveryKey;
    } catch (e) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Failed to create encrypted vault.',
      );
      return null;
    }
  }

  /// Creates the vault without transitioning away from onboarding until user confirms saving the recovery key.
  Future<({KeyEnvelope envelope, String recoveryKey, VaultSession session})?>
  prepareVault(String password) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final created = await _crypto.createVault(password: password);
      await _store.saveEnvelope(created.envelope);
      _setSession(created.session);
      state = state.copyWith(
        envelope: created.envelope,
        session: created.session,
        busy: false,
      );
      return created;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Could not initialize encryption keys.',
      );
      return null;
    }
  }

  /// Unlocks a remote Drive [KeyEnvelope] during onboarding (without transitioning away
  /// until the user finishes optional biometric setup).
  Future<bool> prepareLinkedVault({
    required KeyEnvelope remoteEnvelope,
    required String secret,
    required bool isRecoveryKey,
    String? localDevicePassword,
  }) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      final linked = await _crypto.linkRemoteEnvelope(
        remoteEnvelope: remoteEnvelope,
        secret: secret,
        isRecoveryKey: isRecoveryKey,
        localDevicePassword: localDevicePassword,
      );
      await _store.saveEnvelope(linked.localEnvelope);
      _setSession(linked.session);
      state = state.copyWith(
        envelope: linked.localEnvelope,
        session: linked.session,
        busy: false,
        clearError: true,
      );
      return true;
    } on VaultCryptoException catch (e) {
      state = state.copyWith(busy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Could not unlock Drive vault. Verify your password or recovery key.',
      );
      return false;
    }
  }

  /// Switches the active unlocked session to a linked vault envelope after DB migration.
  Future<void> switchToLinkedVault({
    required KeyEnvelope localEnvelope,
    required VaultSession newSession,
  }) async {
    await _store.saveEnvelope(localEnvelope);
    await _biometrics.disable();
    _setSession(newSession);
    state = state.copyWith(
      status: VaultStatus.unlocked,
      envelope: localEnvelope,
      session: newSession,
      biometricEnabled: false,
      clearError: true,
    );
    _resetInactivityTimer();
  }

  void completeOnboardingUnlock() {
    if (state.session == null) return;
    state = state.copyWith(status: VaultStatus.unlocked, clearError: true);
    _resetInactivityTimer();
  }

  Future<bool> unlockWithPassword(String password) async {
    final env = state.envelope;
    if (env == null) return false;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final session = await _crypto.unlockWithPassword(
        envelope: env,
        password: password,
      );
      _setSession(session);
      state = state.copyWith(
        status: VaultStatus.unlocked,
        session: session,
        busy: false,
        clearError: true,
      );
      _resetInactivityTimer();
      return true;
    } on VaultCryptoException catch (e) {
      state = state.copyWith(busy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Unable to unlock vault. Please try again.',
      );
      return false;
    }
  }

  Future<bool> unlockWithBiometric() async {
    if (!state.biometricEnabled || state.busy) return false;
    state = state.copyWith(busy: true, clearError: true);
    try {
      final outcome = await _biometrics.unlock();
      if (outcome.success && outcome.session != null) {
        _setSession(outcome.session);
        state = state.copyWith(
          status: VaultStatus.unlocked,
          session: outcome.session,
          busy: false,
          clearError: true,
        );
        _resetInactivityTimer();
        return true;
      }
      state = state.copyWith(
        busy: false,
        biometricEnabled: outcome.invalidated ? false : state.biometricEnabled,
        errorMessage: outcome.errorMessage,
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Biometric unlock failed. Please unlock with your password.',
      );
      return false;
    }
  }

  Future<bool> recoverWithKey({
    required String recoveryKey,
    required String newPassword,
  }) async {
    final env = state.envelope;
    if (env == null) {
      state = state.copyWith(
        errorMessage: 'No local vault metadata found on this device.',
      );
      return false;
    }
    state = state.copyWith(busy: true, clearError: true);
    try {
      final recovered = await _crypto.recoverWithRecoveryKey(
        envelope: env,
        recoveryKey: recoveryKey,
        newPassword: newPassword,
      );
      await _store.saveEnvelope(recovered.updatedEnvelope);
      _setSession(recovered.session);
      state = state.copyWith(
        status: VaultStatus.unlocked,
        envelope: recovered.updatedEnvelope,
        session: recovered.session,
        busy: false,
        clearError: true,
      );
      _resetInactivityTimer();
      return true;
    } on VaultCryptoException catch (e) {
      state = state.copyWith(busy: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        errorMessage: 'Recovery failed. Please check your recovery key.',
      );
      return false;
    }
  }

  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final env = state.envelope;
    if (env == null) return 'Vault not initialized.';
    try {
      final updated = await _crypto.changePassword(
        envelope: env,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      await _store.saveEnvelope(updated);
      state = state.copyWith(envelope: updated);
      return null;
    } on VaultCryptoException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not update password.';
    }
  }

  Future<String?> enableBiometrics() async {
    final session = state.session;
    if (session == null) return 'Unlock your vault first.';
    final outcome = await _biometrics.enable(session);
    if (outcome.success) {
      state = state.copyWith(biometricEnabled: true);
      return null;
    }
    return outcome.errorMessage ?? 'Could not enable biometrics.';
  }

  Future<void> disableBiometrics() async {
    await _biometrics.disable();
    state = state.copyWith(biometricEnabled: false);
  }

  /// Replaces the local envelope (e.g. during Drive restore or backup import).
  Future<void> importEnvelope(KeyEnvelope envelope) async {
    await _store.saveEnvelope(envelope);
    _setSession(null);
    state = state.copyWith(
      status: VaultStatus.locked,
      envelope: envelope,
      clearSession: true,
      biometricEnabled: false,
      clearError: true,
    );
  }

  Future<void> setAutoLockMinutes(int minutes) async {
    await _store.saveAutoLockMinutes(minutes);
    state = state.copyWith(autoLockMinutes: minutes);
    _resetInactivityTimer();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _store.saveThemeMode(mode.name);
    state = state.copyWith(themeMode: mode);
  }

  void recordUserActivity() {
    if (state.status == VaultStatus.unlocked) {
      _resetInactivityTimer();
    }
  }

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    if (state.status != VaultStatus.unlocked) return;
    final mins = state.autoLockMinutes;
    if (mins <= 0) return;
    _inactivityTimer = Timer(Duration(minutes: mins), () {
      lock();
    });
  }

  Future<void> handleLifecycleChange(AppLifecycleState lifecycle) async {
    if (state.status != VaultStatus.unlocked) return;
    if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden) {
      await onBeforeLock?.call();
      if (state.autoLockMinutes == 0) {
        await lock();
      } else {
        _backgroundedAt ??= DateTime.now();
      }
    } else if (lifecycle == AppLifecycleState.resumed) {
      final bgAt = _backgroundedAt;
      _backgroundedAt = null;
      if (bgAt != null) {
        final elapsed = DateTime.now().difference(bgAt);
        if (elapsed >= Duration(minutes: state.autoLockMinutes)) {
          await lock();
          return;
        }
      }
      _resetInactivityTimer();
    }
  }

  Future<void> lock() async {
    _inactivityTimer?.cancel();
    _backgroundedAt = null;
    if (state.status != VaultStatus.unlocked) return;
    await onBeforeLock?.call();
    _setSession(null);
    state = state.copyWith(
      status: VaultStatus.locked,
      clearSession: true,
      clearError: true,
    );
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  ThemeMode _parseTheme(String name) => switch (name) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };
}
