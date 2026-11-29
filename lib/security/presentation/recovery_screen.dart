import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/security/crypto/recovery_key.dart';
import 'package:memoir/security/lock/vault_controller.dart';

/// Allows restoring access to the encrypted vault offline using the recovery key.
class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key});

  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> {
  final _keyController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscure = true;
  String? _localError;

  @override
  void dispose() {
    _keyController.dispose();
    _newPasswordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submitRecovery() async {
    final key = _keyController.text.trim();
    final newPw = _newPasswordController.text;
    final confirm = _confirmController.text;

    if (!RecoveryKeyCodec.isValidFormat(key)) {
      setState(() {
        _localError = 'Enter your 32-character recovery key (dashes optional).';
      });
      return;
    }
    if (newPw.length < 8) {
      setState(() => _localError = 'New password must be at least 8 characters.');
      return;
    }
    if (newPw != confirm) {
      setState(() => _localError = 'New passwords do not match.');
      return;
    }
    setState(() => _localError = null);

    final ok = await ref.read(vaultProvider.notifier).recoverWithKey(
      recoveryKey: key,
      newPassword: newPw,
    );
    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final vault = ref.watch(vaultProvider);
    final error = _localError ?? vault.errorMessage;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(LucideIcons300.chevronLeft),
        ),
        title: const Text('Vault Recovery'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: MemoirLayout.maxAuthWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter your recovery key',
                    style: MemoirTypography.serif(
                      color: colors.primaryText,
                      size: 22,
                      weight: 500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Recovery runs locally against your encrypted vault metadata, unwrapping your master key so you can set a new password without losing your journal.',
                    style: MemoirTypography.sans(
                      color: colors.secondaryText,
                      size: 13.5,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _keyController,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Recovery key',
                      hintText: 'XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _newPasswordController,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: 'New password (8+ characters)',
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure ? LucideIcons300.eye : LucideIcons300.eyeOff,
                          size: 18,
                          color: colors.mutedText,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _confirmController,
                    obscureText: _obscure,
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      error,
                      style: MemoirTypography.sans(color: colors.error, size: 13),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: vault.busy ? null : _submitRecovery,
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
                          : const Text('Reset password & unlock'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
