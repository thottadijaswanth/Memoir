import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/presentation/recovery_screen.dart';

/// Serene, privacy-preserving lock screen displaying zero diary content or metadata.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen>
    with WidgetsBindingObserver {
  final _passwordController = TextEditingController();
  bool _obscure = true;
  bool _attemptedAutoBio = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual<VaultState>(vaultProvider, (prev, next) {
      if ((prev?.biometricEnabled != true && next.biometricEnabled) &&
          next.status == VaultStatus.locked) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _maybeTriggerAutoBio(),
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeTriggerAutoBio());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _attemptedAutoBio = false;
    } else if (state == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeTriggerAutoBio());
    }
  }

  Future<void> _maybeTriggerAutoBio() async {
    if (!mounted || _attemptedAutoBio) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }
    final state = ref.read(vaultProvider);
    if (state.biometricEnabled && !state.busy) {
      _attemptedAutoBio = true;
      await ref.read(vaultProvider.notifier).unlockWithBiometric();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final pw = _passwordController.text;
    if (pw.isEmpty) return;
    final ok = await ref.read(vaultProvider.notifier).unlockWithPassword(pw);
    if (ok && mounted) {
      _passwordController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final vault = ref.watch(vaultProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 16,
              right: 20,
              child: IconButton(
                tooltip: isDark ? 'Switch to light theme' : 'Switch to dark theme',
                onPressed: () {
                  ref.read(vaultProvider.notifier).setThemeMode(
                    isDark ? ThemeMode.light : ThemeMode.dark,
                  );
                },
                icon: Icon(
                  isDark ? LucideIcons300.sun : LucideIcons300.moon,
                  size: 18,
                  color: colors.mutedText,
                ),
              ),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 40,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: MemoirLayout.maxAuthWidth,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const MemoirLogo(
                        size: 54,
                        showWordmark: true,
                        subtitle: 'Your thoughts are yours alone.',
                      ),
                      const SizedBox(height: 44),
                      TextField(
                        controller: _passwordController,
                        obscureText: _obscure,
                        autofocus: !vault.biometricEnabled,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) =>
                            ref.read(vaultProvider.notifier).clearError(),
                        onSubmitted: (_) => vault.busy ? null : _unlock(),
                        decoration: InputDecoration(
                          hintText: 'Enter password',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure ? LucideIcons300.eye : LucideIcons300.eyeOff,
                              size: 18,
                              color: colors.mutedText,
                            ),
                          ),
                        ),
                      ),
                      if (vault.errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            vault.errorMessage!,
                            style: MemoirTypography.sans(
                              color: colors.error,
                              size: 13,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: vault.busy ? null : _unlock,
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
                              : const Text('Unlock'),
                        ),
                      ),
                      if (vault.biometricEnabled) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: vault.busy
                                ? null
                                : () => ref
                                    .read(vaultProvider.notifier)
                                    .unlockWithBiometric(),
                            icon: const Icon(LucideIcons300.fingerprint, size: 17),
                            label: Text(
                              Platform.isWindows
                                  ? 'Unlock with Windows Hello'
                                  : 'Unlock with biometrics or device lock',
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      TextButton(
                        onPressed: vault.busy
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const RecoveryScreen(),
                                  ),
                                );
                              },
                        child: Text(
                          'Recover with recovery key',
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
