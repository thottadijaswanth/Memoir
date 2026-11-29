import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/core/widgets/memoir_status_pill.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/sync/drive/sync_engine.dart';

/// Minimal, calm journal home screen with dynamic greeting, today's status,
/// optional On This Day memories, and recent reflections.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.onWriteNew,
    required this.onOpenEntry,
    required this.onOpenCalendar,
    required this.onOpenSyncSettings,
    required this.onOpenSearch,
  });

  final void Function({String? entryDate, bool useTemplate}) onWriteNew;
  final void Function(JournalEntry entry) onOpenEntry;
  final VoidCallback onOpenCalendar;
  final VoidCallback onOpenSyncSettings;
  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.memoirColors;
    final now = DateTime.now();
    final todayKey = MemoirDateFormats.toDayKey(now);
    final entriesAsync = ref.watch(activeEntriesProvider);
    final settings = ref.watch(appSettingsProvider);
    final syncState = ref.watch(syncControllerProvider);

    final entries = entriesAsync.value ?? const <JournalEntry>[];
    final todayEntries = entries.where((e) => e.entryDate == todayKey).toList();
    final recentEntries = entries.take(6).toList();
    final onThisDay = settings.showOnThisDay
        ? entries
            .where((e) {
              final dt = MemoirDateFormats.fromDayKey(e.entryDate);
              return dt.month == now.month &&
                  dt.day == now.day &&
                  dt.year < now.year;
            })
            .toList()
        : const <JournalEntry>[];

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: MemoirLayout.isMobile(context) ? 22 : 40,
          vertical: MemoirLayout.isMobile(context) ? 24 : 44,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: MemoirLayout.maxHomeWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top greeting & subtle sync status
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      MemoirDateFormats.timeOfDayGreeting(now),
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: 30,
                        weight: 500,
                      ),
                    ),
                  ),
                  _SyncIndicator(
                    syncState: syncState,
                    onTap: onOpenSyncSettings,
                  ),
                  if (MemoirLayout.isMobile(context)) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Search journal',
                      onPressed: onOpenSearch,
                      icon: Icon(
                        LucideIcons300.search,
                        size: 19,
                        color: colors.secondaryText,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                MemoirDateFormats.fullEditorialDate(now),
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 14.5,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                todayEntries.isEmpty
                    ? 'Take a quiet moment for yourself.'
                    : 'You wrote ${todayEntries.length} ${todayEntries.length == 1 ? 'reflection' : 'reflections'} today.',
                style: MemoirTypography.serif(
                  color: colors.secondaryText,
                  size: 18,
                  weight: 400,
                  fontStyle: FontStyle.italic,
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: () {
                      if (todayEntries.isNotEmpty) {
                        onOpenEntry(todayEntries.first);
                      } else {
                        onWriteNew(entryDate: todayKey);
                      }
                    },
                    icon: const Icon(LucideIcons300.penLine, size: 16),
                    label: Text(
                      todayEntries.isEmpty
                          ? 'Write today\'s entry'
                          : 'Continue writing',
                    ),
                  ),
                  if (todayEntries.isEmpty)
                    OutlinedButton(
                      onPressed: () => onWriteNew(
                        entryDate: todayKey,
                        useTemplate: true,
                      ),
                      child: const Text('Daily reflection'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => onWriteNew(entryDate: todayKey),
                      child: const Text('New entry for today'),
                    ),
                  TextButton.icon(
                    onPressed: onOpenCalendar,
                    icon: const Icon(LucideIcons300.calendar, size: 15),
                    label: const Text('Calendar'),
                  ),
                ],
              ),

              if (onThisDay.isNotEmpty) ...[
                const SizedBox(height: 44),
                Text(
                  'On this day',
                  style: MemoirTypography.sans(
                    color: colors.mutedText,
                    size: 12,
                    weight: 600,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 12),
                ...onThisDay.map(
                  (entry) => _EntryPreviewRow(
                    entry: entry,
                    showYear: true,
                    onTap: () => onOpenEntry(entry),
                  ),
                ),
              ],

              const SizedBox(height: 44),
              Text(
                'Recent reflections',
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 12,
                  weight: 600,
                  letterSpacing: 0.7,
                ),
              ),
              const SizedBox(height: 10),
              if (recentEntries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    'Your pages are waiting. Every entry stays encrypted on your device and in your personal Drive.',
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 14,
                      height: 1.6,
                    ),
                  ),
                )
              else
                ...recentEntries.map(
                  (entry) => _EntryPreviewRow(
                    entry: entry,
                    onTap: () => onOpenEntry(entry),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator({required this.syncState, required this.onTap});

  final SyncStatusState syncState;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return switch (syncState.status) {
      SyncOverallStatus.disconnected => MemoirStatusPill(
          label: 'Local only',
          icon: LucideIcons300.shieldCheck,
          tone: MemoirStatusTone.neutral,
          onTap: onTap,
        ),
      SyncOverallStatus.synced => MemoirStatusPill(
          label: 'Synced',
          icon: LucideIcons300.cloud,
          tone: MemoirStatusTone.success,
          onTap: onTap,
        ),
      SyncOverallStatus.syncing => MemoirStatusPill(
          label: 'Syncing',
          icon: LucideIcons300.refreshCw,
          tone: MemoirStatusTone.accent,
          onTap: onTap,
        ),
      SyncOverallStatus.offline => MemoirStatusPill(
          label: 'Offline',
          icon: LucideIcons300.cloudOff,
          tone: MemoirStatusTone.neutral,
          onTap: onTap,
        ),
      SyncOverallStatus.pending => MemoirStatusPill(
          label: 'Pending',
          icon: LucideIcons300.cloud,
          tone: MemoirStatusTone.accent,
          onTap: onTap,
        ),
      SyncOverallStatus.conflict => MemoirStatusPill(
          label: 'Conflict',
          icon: LucideIcons300.sparkles,
          tone: MemoirStatusTone.warning,
          onTap: onTap,
        ),
      SyncOverallStatus.vaultMismatch => MemoirStatusPill(
          label: 'Link vault',
          icon: LucideIcons300.keyRound,
          tone: MemoirStatusTone.warning,
          onTap: onTap,
        ),
      SyncOverallStatus.failed => MemoirStatusPill(
          label: 'Sync paused',
          icon: LucideIcons300.cloudOff,
          tone: MemoirStatusTone.error,
          onTap: onTap,
        ),
    };
  }
}

class _EntryPreviewRow extends StatelessWidget {
  const _EntryPreviewRow({
    required this.entry,
    required this.onTap,
    this.showYear = false,
  });

  final JournalEntry entry;
  final VoidCallback onTap;
  final bool showYear;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final date = MemoirDateFormats.fromDayKey(entry.entryDate);
    final dateLabel = showYear
        ? MemoirDateFormats.monthDayYear(date)
        : MemoirDateFormats.monthDay(date);

    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dateLabel,
                        style: MemoirTypography.sans(
                          color: colors.mutedText,
                          size: 12,
                          weight: 500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        entry.displayTitle,
                        style: MemoirTypography.serif(
                          color: colors.primaryText,
                          size: 17.5,
                          weight: 500,
                        ),
                      ),
                      if (entry.previewText.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          entry.previewText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: MemoirTypography.sans(
                            color: colors.secondaryText,
                            size: 13.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (entry.mood != null || entry.attachmentIds.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.attachmentIds.isNotEmpty)
                          Icon(
                            LucideIcons300.image,
                            size: 14,
                            color: colors.mutedText,
                          ),
                        if (entry.mood != null) ...[
                          if (entry.attachmentIds.isNotEmpty)
                            const SizedBox(width: 8),
                          Text(
                            entry.mood!.label,
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const MemoirDivider(opacity: 0.45),
      ],
    );
  }
}
