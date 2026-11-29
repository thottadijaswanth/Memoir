import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/editorial_components.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/core/widgets/memoir_status_pill.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/features/goals/goals_screen.dart';
import 'package:memoir/features/occasions/occasions_screen.dart';
import 'package:memoir/sync/drive/sync_engine.dart';

/// Restrained editorial home screen featuring greeting, Memory of the Day,
/// upcoming occasions, goal progress, and recent entries.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({
    super.key,
    required this.onWriteNew,
    required this.onOpenEntry,
    required this.onOpenCalendar,
    required this.onOpenSyncSettings,
    required this.onOpenSearch,
    this.onOpenEntries,
  });

  final void Function({String? entryDate, bool useTemplate}) onWriteNew;
  final void Function(JournalEntry entry) onOpenEntry;
  final VoidCallback onOpenCalendar;
  final VoidCallback onOpenSyncSettings;
  final VoidCallback onOpenSearch;
  final VoidCallback? onOpenEntries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.memoirColors;
    final now = DateTime.now();
    final todayKey = MemoirDateFormats.toDayKey(now);
    final entriesAsync = ref.watch(activeEntriesProvider);
    final goals = ref.watch(activeGoalsProvider).value ?? const <GoalItem>[];
    final occasions =
        ref.watch(activeOccasionsProvider).value ?? const <OccasionItem>[];
    final settings = ref.watch(appSettingsProvider);
    final syncState = ref.watch(syncControllerProvider);

    final entries = entriesAsync.value ?? const <JournalEntry>[];
    final todayEntries = entries.where((e) => e.entryDate == todayKey).toList();
    final recentEntries = entries.take(5).toList();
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

    final upcomingOccasions = occasions
        .where((o) => o.nextOccurrenceOnOrAfter(now) != null)
        .toList()
      ..sort(
        (a, b) => a
            .nextOccurrenceOnOrAfter(now)!
            .compareTo(b.nextOccurrenceOnOrAfter(now)!),
      );

    final activeGoals = goals
        .where((g) => g.status != GoalStatus.completed)
        .take(3)
        .toList();

    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final horizontalPad = MemoirLayout.isMobile(context) ? 20.0 : 40.0;
    final verticalPad = MemoirLayout.isMobile(context) ? 20.0 : 36.0;

    final headerBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MemoirDateFormats.fullEditorialDate(now).toUpperCase(),
                    style: MemoirTypography.eyebrow(
                      color: colors.bronze,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    MemoirDateFormats.timeOfDayGreeting(now),
                    style: MemoirTypography.serif(
                      color: colors.primaryText,
                      size: isWide ? 33 : 29,
                      weight: 500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _SyncIndicator(
              syncState: syncState,
              onTap: onOpenSyncSettings,
            ),
          ],
        ),
        const SizedBox(height: 16),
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
        const SizedBox(height: 18),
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
      ],
    );

    final memoryOfDaySection = onThisDay.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EditorialSectionHeader(
                title: 'On this day · Memory of the day',
              ),
              const SizedBox(height: 12),
              ...onThisDay.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: EditorialCard(
                    onTap: () => onOpenEntry(entry),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${now.year - MemoirDateFormats.fromDayKey(entry.entryDate).year} year${now.year - MemoirDateFormats.fromDayKey(entry.entryDate).year == 1 ? '' : 's'} ago · ${MemoirDateFormats.monthDayYear(MemoirDateFormats.fromDayKey(entry.entryDate))}',
                          style: MemoirTypography.sans(
                            color: colors.isDark
                                ? colors.accent
                                : colors.primaryText,
                            size: 11.5,
                            weight: 600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          entry.displayTitle,
                          style: MemoirTypography.serif(
                            color: colors.primaryText,
                            size: 18,
                            weight: 500,
                          ),
                        ),
                        if (entry.previewText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            entry.previewText,
                            maxLines: 3,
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
                ),
              ),
            ],
          );

    final occasionsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EditorialSectionHeader(
          title: 'Upcoming Occasions',
          actionLabel: 'Manage',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const OccasionsScreen(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (upcomingOccasions.isEmpty)
          EditorialCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const OccasionsScreen(),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons300.sparkles,
                  size: 15,
                  color: colors.mutedText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Add birthdays, anniversaries, or meaningful dates.',
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 13,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...upcomingOccasions.take(3).map((occ) {
            final next = occ.nextOccurrenceOnOrAfter(now)!;
            final reminderActive =
                settings.occasionRemindersEnabled &&
                occ.isReminderActiveToday(now);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: EditorialCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        OccasionsScreen(initialOccasionId: occ.id),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      reminderActive
                          ? LucideIcons300.bell
                          : LucideIcons300.sparkles,
                      size: 15,
                      color: colors.bronze,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        occ.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MemoirTypography.serif(
                          color: colors.primaryText,
                          size: 16,
                          weight: 500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      MemoirDateFormats.relativeFutureDays(next, now),
                      style: MemoirTypography.sans(
                        color: colors.bronze,
                        size: 12,
                        weight: 600,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );

    final goalsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EditorialSectionHeader(
          title: 'Active Goals',
          actionLabel: 'Manage',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const GoalsScreen(),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (activeGoals.isEmpty)
          EditorialCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const GoalsScreen(),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons300.target,
                  size: 15,
                  color: colors.mutedText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Set personal intentions and milestones.',
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 13,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...activeGoals.map(
            (goal) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: EditorialCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GoalsScreen(initialGoalId: goal.id),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            goal.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MemoirTypography.sans(
                              color: colors.primaryText,
                              size: 14,
                              weight: 600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${goal.effectiveProgress}%',
                          style: MemoirTypography.sans(
                            color: colors.secondaryText,
                            size: 12,
                            weight: 600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    EditorialProgressBar(
                      percent: goal.effectiveProgress,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    final recentSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EditorialSectionHeader(
          title: 'Recent Reflections',
          actionLabel: onOpenEntries != null ? 'View all' : null,
          onAction: onOpenEntries,
        ),
        const SizedBox(height: 10),
        if (recentEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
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
    );

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPad,
          verticalPad,
          horizontalPad,
          verticalPad + 12,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isWide ? 1060 : MemoirLayout.maxHomeWidth,
          ),
          child: isWide
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    headerBlock,
                    const SizedBox(height: 36),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (onThisDay.isNotEmpty) ...[
                                memoryOfDaySection,
                                const SizedBox(height: 32),
                              ],
                              recentSection,
                            ],
                          ),
                        ),
                        const SizedBox(width: 36),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              occasionsSection,
                              const SizedBox(height: 28),
                              goalsSection,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    headerBlock,
                    if (onThisDay.isNotEmpty) ...[
                      const SizedBox(height: 30),
                      memoryOfDaySection,
                    ],
                    if (upcomingOccasions.isNotEmpty) ...[
                      const SizedBox(height: 28),
                      occasionsSection,
                    ],
                    if (activeGoals.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      goalsSection,
                    ],
                    const SizedBox(height: 30),
                    recentSection,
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
  });

  final JournalEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final date = MemoirDateFormats.fromDayKey(entry.entryDate);
    final dateLabel = MemoirDateFormats.monthDay(date);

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
