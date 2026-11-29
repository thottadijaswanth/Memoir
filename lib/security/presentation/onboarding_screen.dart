import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/sync/drive/drive_client.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:memoir/sync/oauth/google_auth_service.dart';

/// Multi-step calm onboarding: privacy model -> password -> recovery key -> biometrics.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.onRestoreFromBackup});

  final VoidCallback? onRestoreFromBackup;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0; // 0: Welcome, 1: Password, 2: Recovery Key, 3: Biometrics, 4: Link Drive Vault
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _driveSecretController = TextEditingController();
  final _devicePwController = TextEditingController();
  final _devicePwConfirmController = TextEditingController();
  bool _obscurePw = true;
  bool _obscureConfirm = true;
  String? _localError;
  String? _recoveryKey;
  bool _confirmedSaved = false;
  bool _copied = false;
  bool _savedToFile = false;
  String? _bioMessage;
  bool _connectingDrive = false;
  KeyEnvelope? _remoteDriveEnvelope;
  String? _connectedDriveEmail;
  bool _linkWithRecoveryKey = false;
  bool _useCustomDevicePassword = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    _driveSecretController.dispose();
    _devicePwController.dispose();
    _devicePwConfirmController.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    final pw = _passwordController.text;
    final confirm = _confirmController.text;
    if (pw.length < 8) {
      setState(() => _localError = 'Use at least 8 characters to protect your journal.');
      return;
    }
    if (pw != confirm) {
      setState(() => _localError = 'Passwords do not match.');
      return;
    }
    setState(() => _localError = null);

    final created = await ref.read(vaultProvider.notifier).prepareVault(pw);
    if (created == null || !mounted) return;
    setState(() {
      _recoveryKey = created.recoveryKey;
      _step = 2;
    });
  }

  Future<void> _saveRecoveryDocument() async {
    final key = _recoveryKey;
    if (key == null) return;
    final content = '''MEMOIR — PRIVATE RECOVERY KEY
====================================================================
Keep this document in a safe, offline place (password manager,
encrypted USB, or printed in a secure drawer).

Your Recovery Key:
$key

IMPORTANT:
- This key restores access to your MEMOIR vault if you forget your password.
- No diary entries, titles, or personal data are stored in this document.
- If you lose both your password and this recovery key, your encrypted
  journal cannot be recovered by anyone.
====================================================================
''';
    try {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Save MEMOIR Recovery Key',
        fileName: 'memoir-recovery-key.txt',
        bytes: Uint8List.fromList(content.codeUnits),
      );
      if (savedUri != null) {
        if (savedUri.scheme == 'file') {
          final file = File.fromUri(savedUri);
          if (!await file.exists()) {
            await file.writeAsString(content);
          }
        }
        if (mounted) setState(() => _savedToFile = true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save file. Copy the key instead.')),
        );
      }
    }
  }

  void _proceedAfterRecovery() {
    if (!_confirmedSaved) return;
    _advanceToBiometricsOrFinish();
  }

  void _advanceToBiometricsOrFinish() {
    final bioSupport = ref.read(vaultProvider).biometricSupport;
    if (bioSupport == BiometricSupportStatus.available) {
      setState(() => _step = 3);
    } else {
      ref.read(vaultProvider.notifier).completeOnboardingUnlock();
    }
  }

  Future<void> _connectDriveVault() async {
    setState(() {
      _connectingDrive = true;
      _localError = null;
    });
    final auth = ref.read(googleAuthServiceProvider);
    try {
      final identity = await auth.signIn();
      final httpClient =
          await auth.createAuthenticatedHttpClient(interactive: true);
      if (httpClient == null) {
        if (mounted) {
          setState(() {
            _connectingDrive = false;
            _localError = 'Could not authorize Google Drive App Data access.';
          });
        }
        return;
      }
      KeyEnvelope? remoteEnv;
      try {
        remoteEnv = await SyncEngine.fetchRemoteEnvelope(
          GoogleDriveAppDataClient(httpClient),
        );
      } finally {
        httpClient.close();
      }

      if (!mounted) return;
      if (remoteEnv == null) {
        setState(() {
          _connectingDrive = false;
          _localError =
              'No existing MEMOIR vault was found on ${identity.email}. Create a new vault below to begin syncing.';
        });
        return;
      }
      setState(() {
        _connectingDrive = false;
        _remoteDriveEnvelope = remoteEnv;
        _connectedDriveEmail = identity.email;
        _step = 4;
      });
    } on OAuthConfigurationException catch (e) {
      if (mounted) {
        setState(() {
          _connectingDrive = false;
          _localError = e.message;
        });
      }
    } on GoogleSignInException catch (e) {
      if (mounted) {
        setState(() {
          _connectingDrive = false;
          _localError = e.code == GoogleSignInExceptionCode.canceled
              ? 'Google sign-in was cancelled.'
              : 'Google sign-in failed (${e.description ?? e.code.name}).';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _connectingDrive = false;
          _localError =
              'Could not reach Google Drive. Check your connection and try again.';
        });
      }
    }
  }

  Future<void> _submitDriveVaultUnlock() async {
    final remoteEnv = _remoteDriveEnvelope;
    if (remoteEnv == null) return;
    final secret = _driveSecretController.text.trim();
    if (secret.isEmpty) {
      setState(() {
        _localError = _linkWithRecoveryKey
            ? 'Enter your 32-character recovery key.'
            : 'Enter your existing vault password.';
      });
      return;
    }
    String? devicePw;
    if (_useCustomDevicePassword) {
      final pw = _devicePwController.text;
      final conf = _devicePwConfirmController.text;
      if (pw.length < 8) {
        setState(() => _localError = 'Device password must be at least 8 characters.');
        return;
      }
      if (pw != conf) {
        setState(() => _localError = 'Device passwords do not match.');
        return;
      }
      devicePw = pw;
    }

    setState(() => _localError = null);
    final ok = await ref.read(vaultProvider.notifier).prepareLinkedVault(
          remoteEnvelope: remoteEnv,
          secret: _linkWithRecoveryKey ? secret : _driveSecretController.text,
          isRecoveryKey: _linkWithRecoveryKey,
          localDevicePassword: devicePw,
        );
    if (!ok || !mounted) return;

    if (_connectedDriveEmail != null) {
      await ref.read(appSettingsProvider.notifier).update(
            (s) => s.copyWith(
              connectedGoogleEmail: _connectedDriveEmail,
              clearLastSyncError: true,
            ),
          );
    }
    _advanceToBiometricsOrFinish();
  }

  Future<void> _activateBiometrics() async {
    final err = await ref.read(vaultProvider.notifier).enableBiometrics();
    if (!mounted) return;
    if (err != null) {
      setState(() => _bioMessage = err);
      return;
    }
    ref.read(vaultProvider.notifier).completeOnboardingUnlock();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final vault = ref.watch(vaultProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: AnimatedSwitcher(
                duration: MemoirLayout.motionDuration(
                  context,
                  MemoirLayout.mediumDuration,
                ),
                child: switch (_step) {
                  0 => _buildWelcomeStep(colors),
                  1 => _buildPasswordStep(colors, vault),
                  2 => _buildRecoveryKeyStep(colors),
                  4 => _buildDriveLinkStep(colors, vault),
                  _ => _buildBiometricStep(colors),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeStep(MemoirColors colors) {
    return Column(
      key: const ValueKey('onboarding_welcome'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Center(
          child: MemoirLogo(
            size: 56,
            showWordmark: true,
            subtitle: 'Your quiet space.',
          ),
        ),
        const SizedBox(height: 40),
        Text(
          'A private place for everything you don\'t say.',
          style: MemoirTypography.serif(
            color: colors.primaryText,
            size: 22,
            weight: 500,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 18),
        _PrivacyPoint(
          icon: LucideIcons300.shieldCheck,
          title: 'Encrypted before it leaves your hands',
          body:
              'Every entry, tag, and photo is encrypted locally with AES-256-GCM using keys derived only on your device.',
        ),
        const SizedBox(height: 14),
        _PrivacyPoint(
          icon: LucideIcons300.cloud,
          title: 'Your own Google Drive, optional sync',
          body:
              'Syncs directly to your personal Google Drive App Data folder as ciphertext. No MEMOIR server ever sees your words.',
        ),
        const SizedBox(height: 14),
        _PrivacyPoint(
          icon: LucideIcons300.keyRound,
          title: 'Offline-first & recoverable by you',
          body:
              'Write freely without internet. A unique recovery key protects access if you ever forget your password.',
        ),
        const SizedBox(height: 36),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _connectingDrive ? null : () => setState(() => _step = 1),
            child: const Text('Create your private vault'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _connectingDrive ? null : _connectDriveVault,
            icon: _connectingDrive
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(LucideIcons300.cloud, size: 16),
            label: Text(
              _connectingDrive
                  ? 'Checking Google Drive…'
                  : 'Sync existing vault from Google Drive',
            ),
          ),
        ),
        if (_localError != null) ...[
          const SizedBox(height: 12),
          Text(
            _localError!,
            style: MemoirTypography.sans(color: colors.error, size: 13),
          ),
        ],
        if (widget.onRestoreFromBackup != null) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: _connectingDrive ? null : widget.onRestoreFromBackup,
              child: const Text('Restore from an encrypted backup'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPasswordStep(MemoirColors colors, VaultState vault) {
    final error = _localError ?? vault.errorMessage;
    return Column(
      key: const ValueKey('onboarding_password'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Set your vault password',
          style: MemoirTypography.serif(
            color: colors.primaryText,
            size: 24,
            weight: 500,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Your password protects your master encryption key via Argon2id. MEMOIR never stores or transmits your password.',
          style: MemoirTypography.sans(
            color: colors.secondaryText,
            size: 14,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _passwordController,
          obscureText: _obscurePw,
          autofocus: true,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Password (8+ characters)',
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscurePw = !_obscurePw),
              icon: Icon(
                _obscurePw ? LucideIcons300.eye : LucideIcons300.eyeOff,
                size: 18,
                color: colors.mutedText,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _confirmController,
          obscureText: _obscureConfirm,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => vault.busy ? null : _submitPassword(),
          decoration: InputDecoration(
            labelText: 'Confirm password',
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
              icon: Icon(
                _obscureConfirm ? LucideIcons300.eye : LucideIcons300.eyeOff,
                size: 18,
                color: colors.mutedText,
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 14),
          Text(
            error,
            style: MemoirTypography.sans(color: colors.error, size: 13),
          ),
        ],
        const SizedBox(height: 28),
        Row(
          children: [
            TextButton(
              onPressed: vault.busy ? null : () => setState(() => _step = 0),
              child: const Text('Back'),
            ),
            const Spacer(),
            ElevatedButton(
              onPressed: vault.busy ? null : _submitPassword,
              child: vault.busy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.isDark
                            ? const Color(0xFF171918)
                            : Colors.white,
                      ),
                    )
                  : const Text('Generate recovery key'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRecoveryKeyStep(MemoirColors colors) {
    final key = _recoveryKey ?? '';
    return Column(
      key: const ValueKey('onboarding_recovery'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Save your recovery key',
          style: MemoirTypography.serif(
            color: colors.primaryText,
            size: 24,
            weight: 500,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'If you forget your password, this 160-bit key is the only way to regain access to your encrypted journal. It is never uploaded in plaintext.',
          style: MemoirTypography.sans(
            color: colors.secondaryText,
            size: 14,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
            border: Border.all(color: colors.divider),
          ),
          child: SelectableText(
            key,
            textAlign: TextAlign.center,
            style: MemoirTypography.sans(
              color: colors.accent,
              size: 15.5,
              weight: 600,
              height: 1.7,
              letterSpacing: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: key));
                  if (mounted) setState(() => _copied = true);
                },
                icon: Icon(
                  _copied ? LucideIcons300.check : LucideIcons300.copy,
                  size: 16,
                ),
                label: Text(_copied ? 'Copied' : 'Copy key'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saveRecoveryDocument,
                icon: Icon(
                  _savedToFile ? LucideIcons300.check : LucideIcons300.download,
                  size: 16,
                ),
                label: Text(_savedToFile ? 'Saved' : 'Save file'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const MemoirDivider(),
        const SizedBox(height: 14),
        InkWell(
          onTap: () => setState(() => _confirmedSaved = !_confirmedSaved),
          borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _confirmedSaved,
                  onChanged: (v) =>
                      setState(() => _confirmedSaved = v ?? false),
                  activeColor: colors.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'I have stored my recovery key safely. I understand losing both my password and recovery key will permanently lock my data.',
                      style: MemoirTypography.sans(
                        color: colors.secondaryText,
                        size: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _confirmedSaved ? _proceedAfterRecovery : null,
            child: const Text('Continue to MEMOIR'),
          ),
        ),
      ],
    );
  }

  Widget _buildBiometricStep(MemoirColors colors) {
    final title = Platform.isWindows
        ? 'Enable Windows Hello?'
        : 'Enable biometric unlock?';
    final subtitle = Platform.isWindows
        ? 'Use Windows Hello for quick daily access while keeping your password and recovery key intact.'
        : 'Use fingerprint, biometrics, or your device lock to unwrap your vault key without typing your password every time.';

    return Column(
      key: const ValueKey('onboarding_biometrics'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(LucideIcons300.fingerprint, size: 36, color: colors.accent),
        const SizedBox(height: 18),
        Text(
          title,
          style: MemoirTypography.serif(
            color: colors.primaryText,
            size: 24,
            weight: 500,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: MemoirTypography.sans(
            color: colors.secondaryText,
            size: 14,
            height: 1.6,
          ),
        ),
        if (_bioMessage != null) ...[
          const SizedBox(height: 14),
          Text(
            _bioMessage!,
            style: MemoirTypography.sans(color: colors.error, size: 13),
          ),
        ],
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _activateBiometrics,
            child: Text(
              Platform.isWindows
                  ? 'Enable Windows Hello'
                  : 'Enable biometric unlock',
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () =>
                ref.read(vaultProvider.notifier).completeOnboardingUnlock(),
            child: const Text('Skip for now'),
          ),
        ),
      ],
    );
  }

  Widget _buildDriveLinkStep(MemoirColors colors, VaultState vault) {
    final error = _localError ?? vault.errorMessage;
    return Column(
      key: const ValueKey('onboarding_drive_link'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Unlock your Drive vault',
          style: MemoirTypography.serif(
            color: colors.primaryText,
            size: 24,
            weight: 500,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Connected to ${_connectedDriveEmail ?? 'Google Drive'}. Enter your vault password or recovery key to unwrap your shared encryption key locally.',
          style: MemoirTypography.sans(
            color: colors.secondaryText,
            size: 14,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 18),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Vault password')),
            ButtonSegment(value: true, label: Text('Recovery key')),
          ],
          selected: {_linkWithRecoveryKey},
          onSelectionChanged: (sel) => setState(() {
            _linkWithRecoveryKey = sel.first;
            _driveSecretController.clear();
            _localError = null;
          }),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _driveSecretController,
          obscureText: !_linkWithRecoveryKey && _obscurePw,
          maxLines: _linkWithRecoveryKey ? 2 : 1,
          textCapitalization: _linkWithRecoveryKey
              ? TextCapitalization.characters
              : TextCapitalization.none,
          decoration: InputDecoration(
            labelText: _linkWithRecoveryKey ? 'Recovery key' : 'Vault password',
            hintText: _linkWithRecoveryKey
                ? 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX'
                : null,
            suffixIcon: _linkWithRecoveryKey
                ? null
                : IconButton(
                    onPressed: () => setState(() => _obscurePw = !_obscurePw),
                    icon: Icon(
                      _obscurePw ? LucideIcons300.eye : LucideIcons300.eyeOff,
                      size: 18,
                      color: colors.mutedText,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 14),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _useCustomDevicePassword,
          activeColor: colors.accent,
          onChanged: (v) =>
              setState(() => _useCustomDevicePassword = v ?? false),
          title: Text(
            'Use a different unlock password on this device',
            style: MemoirTypography.sans(
              color: colors.secondaryText,
              size: 13.5,
            ),
          ),
        ),
        if (_useCustomDevicePassword) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _devicePwController,
            obscureText: _obscureConfirm,
            decoration: const InputDecoration(
              labelText: 'This device\'s password (8+ characters)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _devicePwConfirmController,
            obscureText: _obscureConfirm,
            decoration: const InputDecoration(
              labelText: 'Confirm device password',
            ),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 14),
          Text(
            error,
            style: MemoirTypography.sans(color: colors.error, size: 13),
          ),
        ],
        const SizedBox(height: 24),
        Row(
          children: [
            TextButton(
              onPressed: vault.busy ? null : () => setState(() => _step = 0),
              child: const Text('Back'),
            ),
            const Spacer(),
            ElevatedButton(
              onPressed: vault.busy ? null : _submitDriveVaultUnlock,
              child: vault.busy
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.isDark
                            ? const Color(0xFF171918)
                            : Colors.white,
                      ),
                    )
                  : const Text('Unlock & sync'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PrivacyPoint extends StatelessWidget {
  const _PrivacyPoint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: colors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: MemoirTypography.sans(
                  color: colors.primaryText,
                  size: 14,
                  weight: 500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 13,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
