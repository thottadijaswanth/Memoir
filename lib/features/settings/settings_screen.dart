import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/features/journal/conflict_dialog.dart';
import 'package:memoir/features/settings/change_password_dialog.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/sync/backup/backup_service.dart';
import 'package:memoir/sync/drive/sync_engine.dart';
import 'package:url_launcher/url_launcher.dart';

/// Minimal, logically grouped Settings screen for Appearance, Security,
/// Google Drive Sync, Encrypted Backups, and About.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busyBackup = false;
  bool _busyConnect = false;

  Future<void> _exportBackup() async {
    final vault = ref.read(vaultProvider);
    final backup = ref.read(backupServiceProvider);
    if (vault.session == null || vault.envelope == null || backup == null) {
      return;
    }

    setState(() => _busyBackup = true);
    try {
      final bytes = await backup.exportEncryptedBackup(
        envelope: vault.envelope!,
        session: vault.session!,
      );
      final dayStamp = MemoirDateFormats.toDayKey(DateTime.now());
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Export Encrypted MEMOIR Backup',
        fileName: 'memoir-backup-$dayStamp.memoirbackup',
        bytes: bytes,
      );
      if (savedUri != null) {
        if (savedUri.scheme == 'file') {
          final f = File.fromUri(savedUri);
          if (!await f.exists()) {
            await f.writeAsBytes(bytes, flush: true);
          }
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Encrypted backup exported.')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not export backup.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _restoreBackup() async {
    final vault = ref.read(vaultProvider);
    final backup = ref.read(backupServiceProvider);
    if (vault.session == null || backup == null) return;

    final file = await FilePicker.pickFile(
      dialogTitle: 'Select MEMOIR Encrypted Backup',
      type: FileType.any,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();

    if (!mounted) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore encrypted backup?'),
        content: const Text(
          'MEMOIR will verify the AES-256-GCM signature and merge entries into your journal without overwriting newer entries.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (proceed != true) return;

    setState(() => _busyBackup = true);
    try {
      final summary = await backup.restoreEncryptedBackup(
        bytes: Uint8List.fromList(bytes),
        session: vault.session!,
      );
      ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restored ${summary.importedEntries} entries, '
              '${summary.importedGoals} goals, and '
              '${summary.importedOccasions} occasions.',
            ),
          ),
        );
      }
    } on BackupValidationException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBackup = false);
    }
  }

  Future<void> _connectGoogle() async {
    setState(() => _busyConnect = true);
    final err =
        await ref.read(syncControllerProvider.notifier).connectGoogleAccount();
    if (mounted) {
      setState(() => _busyConnect = false);
      if (err != null) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Google Drive setup'),
            content: Text(err),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final vault = ref.watch(vaultProvider);
    final settings = ref.watch(appSettingsProvider);
    final syncState = ref.watch(syncControllerProvider);
    final conflicts = ref.watch(unresolvedConflictsProvider).value ?? const [];

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: MemoirLayout.isMobile(context) ? 20 : 40,
          vertical: MemoirLayout.isMobile(context) ? 20 : 34,
        ),
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: MemoirLayout.maxSettingsWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Settings',
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 26,
                  weight: 500,
                ),
              ),
              const SizedBox(height: 28),

              // APPEARANCE
              const _SectionHeader('Appearance'),
              _SettingTile(
                title: 'Theme',
                stackOnMobile: true,
                trailing: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text('System'),
                    ),
                  ],
                  selected: {vault.themeMode},
                  onSelectionChanged: (set) => ref
                      .read(vaultProvider.notifier)
                      .setThemeMode(set.first),
                ),
              ),
              const MemoirDivider(opacity: 0.45),
              _SettingTile(
                title: 'Journal font size (${settings.journalFontSize.round()} pt)',
                trailing: SizedBox(
                  width: 150,
                  child: Slider(
                    min: 14,
                    max: 22,
                    divisions: 8,
                    value: settings.journalFontSize,
                    activeColor: colors.accent,
                    onChanged: (v) => ref
                        .read(appSettingsProvider.notifier)
                        .update((s) => s.copyWith(journalFontSize: v)),
                  ),
                ),
              ),
              const MemoirDivider(opacity: 0.45),
              _SettingsSwitchTile(
                title: 'Serif writing typeface (Lora)',
                value: settings.useSerifBody,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update((s) => s.copyWith(useSerifBody: v)),
              ),
              _SettingsSwitchTile(
                title: 'Show "On this day"',
                value: settings.showOnThisDay,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update((s) => s.copyWith(showOnThisDay: v)),
              ),
              _SettingsSwitchTile(
                title: 'Optional mood selector',
                value: settings.showMoodSelector,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update((s) => s.copyWith(showMoodSelector: v)),
              ),

              const SizedBox(height: 30),
              // REMINDERS
              const _SectionHeader('Reminders'),
              _SettingsSwitchTile(
                title: 'Occasion reminders',
                value: settings.occasionRemindersEnabled,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update((s) => s.copyWith(occasionRemindersEnabled: v)),
              ),
              _SettingsSwitchTile(
                title: 'Goal target reminders',
                value: settings.goalRemindersEnabled,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .update((s) => s.copyWith(goalRemindersEnabled: v)),
              ),

              const SizedBox(height: 30),
              // SECURITY
              const _SectionHeader('Security'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons300.keyRound, size: 19),
                title: const Text('Change password'),
                trailing: const Icon(LucideIcons300.chevronRight, size: 17),
                onTap: () async {
                  final changed = await showDialog<bool>(
                    context: context,
                    builder: (_) => const ChangePasswordDialog(),
                  );
                  if (changed == true && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Vault password updated.')),
                    );
                  }
                },
              ),
              const MemoirDivider(opacity: 0.45),
              _SettingTile(
                title: 'Auto-lock',
                trailing: DropdownButton<int>(
                  value: vault.autoLockMinutes,
                  underline: const SizedBox.shrink(),
                  dropdownColor: colors.elevatedSurface,
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('Immediately')),
                    DropdownMenuItem(value: 1, child: Text('1 minute')),
                    DropdownMenuItem(value: 5, child: Text('5 minutes')),
                    DropdownMenuItem(value: 15, child: Text('15 minutes')),
                    DropdownMenuItem(value: 30, child: Text('30 minutes')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      ref.read(vaultProvider.notifier).setAutoLockMinutes(v);
                    }
                  },
                ),
              ),
              const MemoirDivider(opacity: 0.45),
              if (vault.biometricSupport != BiometricSupportStatus.unavailable)
                _SettingsSwitchTile(
                  title: Platform.isWindows
                      ? 'Windows Hello unlock'
                      : 'Biometric unlock',
                  value: vault.biometricEnabled,
                  onChanged: (enable) async {
                    if (enable) {
                      final err = await ref
                          .read(vaultProvider.notifier)
                          .enableBiometrics();
                      if (err != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err)),
                        );
                      }
                    } else {
                      await ref
                          .read(vaultProvider.notifier)
                          .disableBiometrics();
                    }
                  },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons300.lock, size: 19),
                title: const Text('Lock vault now'),
                onTap: () => ref.read(vaultProvider.notifier).lock(),
              ),

              const SizedBox(height: 30),
              // GOOGLE DRIVE SYNCHRONIZATION
              const _SectionHeader('Google Drive Sync'),
              if (syncState.connectedEmail == null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons300.cloud, size: 19),
                  title: const Text('Connect Google Drive'),
                  trailing: _busyConnect
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : OutlinedButton(
                          onPressed: _connectGoogle,
                          child: const Text('Connect'),
                        ),
                )
              else ...[
                if (MemoirLayout.isMobile(context))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Icon(LucideIcons300.cloud, size: 19),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    syncState.connectedEmail!,
                                    softWrap: true,
                                    style: MemoirTypography.sans(
                                      color: colors.primaryText,
                                      size: 14.5,
                                      weight: 500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_syncStatusText(syncState)} · ${MemoirDateFormats.relativeSyncTime(syncState.lastSyncedAtUtc)}',
                                    style: MemoirTypography.sans(
                                      color: colors.mutedText,
                                      size: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.only(left: 33),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed:
                                    syncState.status == SyncOverallStatus.syncing
                                        ? null
                                        : () => ref
                                            .read(
                                              syncControllerProvider.notifier,
                                            )
                                            .syncNow(interactiveAuth: true),
                                child: const Text('Sync now'),
                              ),
                              TextButton(
                                onPressed: () => ref
                                    .read(syncControllerProvider.notifier)
                                    .disconnectGoogleAccount(),
                                child: const Text('Disconnect'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons300.cloud, size: 19),
                    title: Text(syncState.connectedEmail!),
                    subtitle: Text(
                      '${_syncStatusText(syncState)} · ${MemoirDateFormats.relativeSyncTime(syncState.lastSyncedAtUtc)}',
                      style: MemoirTypography.sans(
                        color: colors.mutedText,
                        size: 12.5,
                      ),
                    ),
                    trailing: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed:
                              syncState.status == SyncOverallStatus.syncing
                                  ? null
                                  : () => ref
                                      .read(syncControllerProvider.notifier)
                                      .syncNow(interactiveAuth: true),
                          child: const Text('Sync now'),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(syncControllerProvider.notifier)
                              .disconnectGoogleAccount(),
                          child: const Text('Disconnect'),
                        ),
                      ],
                    ),
                  ),
                if (syncState.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      syncState.errorMessage!,
                      style: MemoirTypography.sans(
                        color: colors.error,
                        size: 12.5,
                      ),
                    ),
                  ),
                if (syncState.status == SyncOverallStatus.vaultMismatch &&
                    syncState.mismatchRemoteEnvelope != null) ...[
                  const MemoirDivider(opacity: 0.45),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      LucideIcons300.keyRound,
                      size: 19,
                      color: colors.warning,
                    ),
                    title: const Text('Existing Drive vault detected'),
                    trailing: ElevatedButton(
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (_) => _LinkDriveVaultDialog(
                            remoteEnvelope: syncState.mismatchRemoteEnvelope!,
                          ),
                        );
                      },
                      child: const Text('Link vault'),
                    ),
                  ),
                ],
              ],
              if (conflicts.isNotEmpty) ...[
                const MemoirDivider(opacity: 0.45),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    LucideIcons300.sparkles,
                    size: 19,
                    color: colors.warning,
                  ),
                  title: Text('${conflicts.length} sync conflict(s)'),
                  trailing: OutlinedButton(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (_) =>
                            ConflictResolutionDialog(conflict: conflicts.first),
                      );
                    },
                    child: const Text('Resolve'),
                  ),
                ),
              ],

              const SizedBox(height: 30),
              // BACKUP & RESTORE
              const _SectionHeader('Encrypted Backup'),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons300.download, size: 19),
                title: const Text('Export encrypted backup'),
                trailing: _busyBackup
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : OutlinedButton(
                        onPressed: _exportBackup,
                        child: const Text('Export'),
                      ),
              ),
              const MemoirDivider(opacity: 0.45),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons300.upload, size: 19),
                title: const Text('Restore encrypted backup'),
                trailing: OutlinedButton(
                  onPressed: _busyBackup ? null : _restoreBackup,
                  child: const Text('Restore'),
                ),
              ),

              const SizedBox(height: 30),
              // ABOUT
              const _SectionHeader('About MEMOIR'),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(LucideIcons300.shieldCheck, size: 19),
                title: Text('MEMOIR v2.0.0'),
              ),
              const MemoirDivider(opacity: 0.45),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Privacy Policy'),
                trailing: const Icon(LucideIcons300.chevronRight, size: 17),
                onTap: () => launchUrl(
                  Uri.parse(
                    'https://thottadijaswanth.github.io/Memoir/privacy-policy.html',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              const MemoirDivider(opacity: 0.45),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Open-source repository & license'),
                trailing: const Icon(LucideIcons300.chevronRight, size: 17),
                onTap: () => launchUrl(
                  Uri.parse('https://github.com/thottadijaswanth/Memoir'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  String _syncStatusText(SyncStatusState s) {
    return switch (s.status) {
      SyncOverallStatus.synced => 'Synced',
      SyncOverallStatus.syncing => 'Syncing…',
      SyncOverallStatus.offline => 'Offline (${s.pendingCount} pending)',
      SyncOverallStatus.pending => '${s.pendingCount} pending',
      SyncOverallStatus.conflict => 'Conflict detected',
      SyncOverallStatus.vaultMismatch => 'Vault link required',
      SyncOverallStatus.failed => 'Paused',
      SyncOverallStatus.disconnected => 'Disconnected',
    };
  }
}

class _LinkDriveVaultDialog extends ConsumerStatefulWidget {
  const _LinkDriveVaultDialog({required this.remoteEnvelope});

  final KeyEnvelope remoteEnvelope;

  @override
  ConsumerState<_LinkDriveVaultDialog> createState() =>
      _LinkDriveVaultDialogState();
}

class _LinkDriveVaultDialogState extends ConsumerState<_LinkDriveVaultDialog> {
  final _secretCtrl = TextEditingController();
  final _localPwCtrl = TextEditingController();
  final _localPwConfirmCtrl = TextEditingController();
  bool _useRecovery = false;
  bool _useCustomLocalPw = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _secretCtrl.dispose();
    _localPwCtrl.dispose();
    _localPwConfirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final secret = _secretCtrl.text;
    if (secret.trim().isEmpty) {
      setState(() {
        _error = _useRecovery
            ? 'Enter your recovery key.'
            : 'Enter your Google Drive vault password.';
      });
      return;
    }

    String? localPw;
    if (_useCustomLocalPw) {
      if (_localPwCtrl.text.length < 8) {
        setState(() => _error = 'Device password must be at least 8 characters.');
        return;
      }
      if (_localPwCtrl.text != _localPwConfirmCtrl.text) {
        setState(() => _error = 'Device passwords do not match.');
        return;
      }
      localPw = _localPwCtrl.text;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final err = await ref
        .read(syncControllerProvider.notifier)
        .linkMismatchWithRemoteVault(
          remoteEnvelope: widget.remoteEnvelope,
          secret: _useRecovery ? secret.trim() : secret,
          isRecoveryKey: _useRecovery,
          localDevicePassword: localPw,
        );

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Vault linked and synchronized safely.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return AlertDialog(
      title: const Text('Unlock & link Drive vault'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter the password or recovery key for the vault stored on Google Drive. Any entries created on this device will be safely migrated and preserved.',
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Password')),
                  ButtonSegment(value: true, label: Text('Recovery key')),
                ],
                selected: {_useRecovery},
                onSelectionChanged: (s) => setState(() {
                  _useRecovery = s.first;
                  _secretCtrl.clear();
                  _error = null;
                }),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _secretCtrl,
                obscureText: !_useRecovery && _obscure,
                maxLines: _useRecovery ? 2 : 1,
                decoration: InputDecoration(
                  labelText:
                      _useRecovery ? 'Recovery key' : 'Drive vault password',
                  suffixIcon: _useRecovery
                      ? null
                      : IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure ? LucideIcons300.eye : LucideIcons300.eyeOff,
                            size: 17,
                            color: colors.mutedText,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _useCustomLocalPw,
                activeColor: colors.accent,
                onChanged: (v) =>
                    setState(() => _useCustomLocalPw = v ?? false),
                title: Text(
                  'Keep a separate local password on this device',
                  style: MemoirTypography.sans(
                    color: colors.secondaryText,
                    size: 13,
                  ),
                ),
              ),
              if (_useCustomLocalPw) ...[
                TextField(
                  controller: _localPwCtrl,
                  obscureText: _obscure,
                  decoration: const InputDecoration(
                    labelText: 'Local password (8+ characters)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _localPwConfirmCtrl,
                  obscureText: _obscure,
                  decoration: const InputDecoration(
                    labelText: 'Confirm local password',
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: MemoirTypography.sans(color: colors.error, size: 13),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Link & sync'),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title.toUpperCase(),
        style: MemoirTypography.sans(
          color: colors.mutedText,
          size: 11.5,
          weight: 600,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final isAndroidDark =
        Theme.of(context).platform == TargetPlatform.android && colors.isDark;
    if (!isAndroidDark) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: value,
        onChanged: onChanged,
      );
    }

    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: MemoirTypography.sans(
          color: value ? colors.primaryText : colors.mutedText,
          size: 14.5,
          weight: value ? 500 : 400,
        ),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.title,
    required this.trailing,
    this.stackOnMobile = false,
  });

  final String title;
  final Widget trailing;
  final bool stackOnMobile;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final shouldStack = stackOnMobile && MemoirLayout.isMobile(context);

    if (shouldStack) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MemoirTypography.sans(
                color: colors.primaryText,
                size: 14.5,
                weight: 500,
              ),
            ),
            const SizedBox(height: 10),
            trailing,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MemoirTypography.sans(
                color: colors.primaryText,
                size: 14.5,
                weight: 500,
              ),
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}
