import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/sync_conflict.dart';

/// Displays local vs remote versions of a conflicted entry without discarding either.
class ConflictResolutionDialog extends ConsumerWidget {
  const ConflictResolutionDialog({super.key, required this.conflict});

  final SyncConflict conflict;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.memoirColors;
    final repo = ref.read(journalRepositoryProvider);

    Future<void> resolve(
      JournalEntry chosen, {
      bool keepBoth = false,
    }) async {
      if (repo == null) return;
      await repo.resolveConflictWithChoice(
        conflict: conflict,
        chosen: chosen,
        keepRemoteAsSeparateEntry: keepBoth,
      );
      ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
      if (context.mounted) Navigator.of(context).pop();
    }

    return AlertDialog(
      title: const Text('Resolve sync conflict'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This entry was edited on two devices before syncing. Nothing has been overwritten — choose how to preserve your words.',
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 13.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 18),
              _VersionBox(
                label: 'This device',
                entry: conflict.localEntry,
              ),
              const SizedBox(height: 14),
              _VersionBox(
                label: 'Synced from Google Drive',
                entry: conflict.remoteEntry,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => resolve(conflict.localEntry, keepBoth: true),
          child: const Text('Keep both'),
        ),
        OutlinedButton(
          onPressed: () => resolve(conflict.remoteEntry),
          child: const Text('Use synced'),
        ),
        ElevatedButton(
          onPressed: () => resolve(conflict.localEntry),
          child: const Text('Keep this device'),
        ),
      ],
    );
  }
}

class _VersionBox extends StatelessWidget {
  const _VersionBox({required this.label, required this.entry});

  final String label;
  final JournalEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.elevatedSurface,
        borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
        border: Border.all(color: colors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: MemoirTypography.sans(
                  color: colors.accent,
                  size: 12,
                  weight: 600,
                ),
              ),
              const Spacer(),
              Text(
                'Updated ${MemoirDateFormats.relativeSyncTime(entry.updatedAtUtc)}',
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            entry.displayTitle,
            style: MemoirTypography.serif(
              color: colors.primaryText,
              size: 16,
              weight: 500,
            ),
          ),
          if (entry.plainText.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              entry.plainText.trim(),
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: MemoirTypography.sans(
                color: colors.secondaryText,
                size: 13,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
