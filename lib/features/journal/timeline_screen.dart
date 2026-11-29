import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/editorial_components.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/domain/models/sync_conflict.dart';
import 'package:memoir/features/goals/goals_screen.dart';
import 'package:memoir/features/journal/conflict_dialog.dart';
import 'package:memoir/features/occasions/occasions_screen.dart';
import 'package:memoir/security/lock/vault_controller.dart';

/// Chronological journal Entries view with integrated search, editorial category
/// filters, quick access to Goals & Occasions, and desktop split-view reader.
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({
    super.key,
    required this.onOpenEntry,
    required this.onWriteNew,
    required this.onOpenSearch,
  });

  final void Function(JournalEntry entry) onOpenEntry;
  final VoidCallback onWriteNew;
  final VoidCallback onOpenSearch;

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  EntryFilter _selectedFilter = EntryFilter.all;
  String? _selectedCustomTag;
  String? _selectedEntryId;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<JournalEntry> _filterAndSort(
    List<JournalEntry> allEntries,
    Map<String, String> goalNames,
    Map<String, String> occasionNames,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    final result = allEntries.where((entry) {
      if (!entry.matchesFilter(_selectedFilter)) return false;
      if (_selectedCustomTag != null &&
          !entry.tags.any(
            (t) => t.toLowerCase() == _selectedCustomTag!.toLowerCase(),
          )) {
        return false;
      }
      if (q.isEmpty) return true;
      final titleMatch = (entry.title ?? '').toLowerCase().contains(q);
      final bodyMatch = entry.plainText.toLowerCase().contains(q);
      final tagMatch = entry.tags.any((t) => t.toLowerCase().contains(q));
      final goalMatch = entry.linkedGoalIds.any(
        (id) => (goalNames[id] ?? '').toLowerCase().contains(q),
      );
      final occasionMatch = entry.linkedOccasionIds.any(
        (id) => (occasionNames[id] ?? '').toLowerCase().contains(q),
      );
      return titleMatch ||
          bodyMatch ||
          tagMatch ||
          goalMatch ||
          occasionMatch;
    }).toList();

    result.sort((a, b) {
      final byDate = b.entryDate.compareTo(a.entryDate);
      if (byDate != 0) return byDate;
      return b.createdAtUtc.compareTo(a.createdAtUtc);
    });
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final entriesAsync = ref.watch(activeEntriesProvider);
    final deletedAsync = ref.watch(deletedEntriesProvider);
    final conflictsAsync = ref.watch(unresolvedConflictsProvider);
    final goals = ref.watch(activeGoalsProvider).value ?? const <GoalItem>[];
    final occasions =
        ref.watch(activeOccasionsProvider).value ?? const <OccasionItem>[];
    final allEntries = entriesAsync.value ?? const <JournalEntry>[];
    final deletedEntries = deletedAsync.value ?? const <JournalEntry>[];
    final conflicts = conflictsAsync.value ?? const <SyncConflict>[];

    final goalNames = {for (final g in goals) g.id: g.title};
    final occasionNames = {for (final o in occasions) o.id: o.name};

    final structuredLower = {
      for (final c in EntryCategories.all) c.toLowerCase(),
    };
    final customTags = <String>{};
    for (final e in allEntries) {
      for (final t in e.tags) {
        if (!structuredLower.contains(t.toLowerCase())) {
          customTags.add(t);
        }
      }
    }
    final sortedCustomTags = customTags.toList()..sort();
    final filtered = _filterAndSort(allEntries, goalNames, occasionNames);

    final isWide = MediaQuery.sizeOf(context).width >= 940;
    JournalEntry? activeSelection;
    if (isWide && filtered.isNotEmpty) {
      activeSelection = filtered.firstWhere(
        (e) => e.id == _selectedEntryId,
        orElse: () => filtered.first,
      );
    }

    final isMobile = MemoirLayout.isMobile(context);
    final horizontalPad = isMobile ? 20.0 : 28.0;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            isMobile ? 16 : 20,
            horizontalPad,
            10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'Your Entries',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: isMobile ? 25 : 27,
                        weight: 500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!isMobile) ...[
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsScreen(),
                        ),
                      ),
                      icon: const Icon(LucideIcons300.target, size: 14),
                      label: const Text('Goals'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const OccasionsScreen(),
                        ),
                      ),
                      icon: const Icon(LucideIcons300.sparkles, size: 14),
                      label: const Text('Occasions'),
                    ),
                    const SizedBox(width: 6),
                  ],
                  IconButton(
                    tooltip: 'New entry',
                    onPressed: widget.onWriteNew,
                    icon: Icon(
                      LucideIcons300.penLine,
                      size: 19,
                      color: colors.isDark ? colors.accent : colors.primaryText,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More options',
                    icon: Icon(
                      LucideIcons300.ellipsisVertical,
                      size: 19,
                      color: colors.secondaryText,
                    ),
                    onSelected: (value) {
                      switch (value) {
                        case 'goals':
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const GoalsScreen(),
                            ),
                          );
                        case 'occasions':
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const OccasionsScreen(),
                            ),
                          );
                        case 'trash':
                          _showDeletedSheet(context);
                      }
                    },
                    itemBuilder: (_) => [
                      if (isMobile) ...[
                        const PopupMenuItem(
                          value: 'goals',
                          child: Row(
                            children: [
                              Icon(LucideIcons300.target, size: 16),
                              SizedBox(width: 10),
                              Text('Goals'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'occasions',
                          child: Row(
                            children: [
                              Icon(LucideIcons300.sparkles, size: 16),
                              SizedBox(width: 10),
                              Text('Occasions'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                      ],
                      PopupMenuItem(
                        value: 'trash',
                        child: Row(
                          children: [
                            const Icon(LucideIcons300.trash2, size: 16),
                            const SizedBox(width: 10),
                            Text(
                              deletedEntries.isEmpty
                                  ? 'Trash'
                                  : 'Trash (${deletedEntries.length})',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Chronological pages across reflections, milestones, and goals.',
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 13.5,
                ),
              ),
              if (isMobile) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    EditorialChip(
                      label: 'Goals',
                      icon: LucideIcons300.target,
                      compact: true,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const GoalsScreen(),
                        ),
                      ),
                    ),
                    EditorialChip(
                      label: 'Occasions',
                      icon: LucideIcons300.sparkles,
                      compact: true,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const OccasionsScreen(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Search entries, tags, goals, or occasions…',
                  isDense: true,
                  prefixIcon: const Icon(LucideIcons300.search, size: 16),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons300.x, size: 15),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),

        if (conflicts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            child: InkWell(
              onTap: () {
                showDialog<void>(
                  context: context,
                  builder: (_) =>
                      ConflictResolutionDialog(conflict: conflicts.first),
                );
              },
              borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: colors.accentSubtle,
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
                  border:
                      Border.all(color: colors.warning.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons300.sparkles, size: 16, color: colors.warning),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${conflicts.length} entry ${conflicts.length == 1 ? 'conflict needs' : 'conflicts need'} your review.',
                        style: MemoirTypography.sans(
                          color: colors.primaryText,
                          size: 13,
                        ),
                      ),
                    ),
                    Text(
                      'Review',
                      style: MemoirTypography.sans(
                        color: colors.accent,
                        size: 13,
                        weight: 600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: horizontalPad),
            children: [
              ...EntryFilter.values.map(
                (filter) => Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                  child: EditorialChip(
                    label: filter.label,
                    selected: _selectedFilter == filter &&
                        _selectedCustomTag == null,
                    onTap: () => setState(() {
                      _selectedFilter = filter;
                      _selectedCustomTag = null;
                    }),
                  ),
                ),
              ),
              ...sortedCustomTags.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                  child: EditorialChip(
                    label: '#$t',
                    selected: _selectedCustomTag == t,
                    onTap: () => setState(() {
                      _selectedCustomTag = _selectedCustomTag == t ? null : t;
                      if (_selectedCustomTag != null) {
                        _selectedFilter = EntryFilter.all;
                      }
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        const MemoirDivider(opacity: 0.5),

        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No reflections here yet.',
                          style: MemoirTypography.serif(
                            color: colors.secondaryText,
                            size: 19,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: widget.onWriteNew,
                          icon: const Icon(LucideIcons300.penLine, size: 15),
                          label: const Text('Begin an entry'),
                        ),
                      ],
                    ),
                  ),
                )
              : isWide
                  ? Row(
                      children: [
                        SizedBox(
                          width: MemoirLayout.timelineMasterWidth,
                          child: _TimelineList(
                            entries: filtered,
                            selectedId: activeSelection?.id,
                            onSelect: (e) =>
                                setState(() => _selectedEntryId = e.id),
                          ),
                        ),
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: colors.divider.withValues(alpha: 0.6),
                        ),
                        Expanded(
                          child: activeSelection == null
                              ? const SizedBox.shrink()
                              : _DesktopEntryReader(
                                  entry: activeSelection,
                                  conflicts: conflicts,
                                  onEdit: () =>
                                      widget.onOpenEntry(activeSelection!),
                                ),
                        ),
                      ],
                    )
                  : _TimelineList(
                      entries: filtered,
                      selectedId: null,
                      onSelect: widget.onOpenEntry,
                    ),
        ),
      ],
    );
  }

  void _showDeletedSheet(BuildContext context) {
    final colors = context.memoirColors;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      builder: (_) => const _TrashBottomSheet(),
    );
  }
}

class _TrashBottomSheet extends ConsumerWidget {
  const _TrashBottomSheet();

  Future<void> _confirmPermanentDelete(
    BuildContext context,
    WidgetRef ref,
    JournalEntry entry,
  ) async {
    final colors = context.memoirColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete permanently?'),
        content: Text(
          '"${entry.displayTitle}" will be permanently removed from this device and synced cloud storage.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete forever'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(journalRepositoryProvider)?.permanentlyDeleteEntry(entry.id);
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _confirmEmptyTrash(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final colors = context.memoirColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Empty Trash?'),
        content: Text(
          'Permanently delete all $count ${count == 1 ? 'entry' : 'entries'} in Trash? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Empty Trash'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(journalRepositoryProvider)?.emptyTrash();
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.memoirColors;
    final rawDeleted =
        ref.watch(deletedEntriesProvider).value ?? const <JournalEntry>[];
    final seenIds = <String>{};
    final deleted = [
      for (final item in rawDeleted)
        if (seenIds.add(item.id)) item,
    ];

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Trash',
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: 21,
                        weight: 500,
                      ),
                    ),
                  ),
                  if (deleted.isNotEmpty)
                    TextButton(
                      onPressed: () =>
                          _confirmEmptyTrash(context, ref, deleted.length),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.error,
                      ),
                      child: const Text('Empty Trash'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (deleted.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Trash is empty.',
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 14,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: deleted.length,
                    separatorBuilder: (_, _) =>
                        const MemoirDivider(opacity: 0.4),
                    itemBuilder: (_, idx) {
                      final e = deleted[idx];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          e.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MemoirTypography.serif(
                            color: colors.primaryText,
                            size: 16,
                          ),
                        ),
                        subtitle: Text(
                          MemoirDateFormats.monthDayYear(
                            MemoirDateFormats.fromDayKey(e.entryDate),
                          ),
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 12,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () async {
                                await ref
                                    .read(journalRepositoryProvider)
                                    ?.restoreDeletedEntry(e.id);
                                ref
                                    .read(syncControllerProvider.notifier)
                                    .scheduleDebouncedSync();
                              },
                              child: const Text('Restore'),
                            ),
                            IconButton(
                              tooltip: 'Delete permanently',
                              onPressed: () =>
                                  _confirmPermanentDelete(context, ref, e),
                              icon: Icon(
                                LucideIcons300.trash2,
                                size: 16,
                                color: colors.error,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineList extends StatelessWidget {
  const _TimelineList({
    required this.entries,
    required this.selectedId,
    required this.onSelect,
  });

  final List<JournalEntry> entries;
  final String? selectedId;
  final ValueChanged<JournalEntry> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (ctx, index) {
        final entry = entries[index];
        final date = MemoirDateFormats.fromDayKey(entry.entryDate);
        final prevDate = index > 0
            ? MemoirDateFormats.fromDayKey(entries[index - 1].entryDate)
            : null;
        final showMonthHeader = prevDate == null ||
            prevDate.year != date.year ||
            prevDate.month != date.month;
        final isSelected = entry.id == selectedId;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showMonthHeader)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 6),
                child: Text(
                  MemoirDateFormats.monthYear(date).toUpperCase(),
                  style: MemoirTypography.sans(
                    color: colors.mutedText,
                    size: 11,
                    weight: 600,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
            Material(
              color: isSelected ? colors.surface : Colors.transparent,
              child: InkWell(
                onTap: () => onSelect(entry),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '${MemoirDateFormats.shortMonthDay(date)} · ${MemoirDateFormats.timeShort(entry.createdAtUtc)}',
                            style: MemoirTypography.sans(
                              color: isSelected
                                  ? colors.accent
                                  : colors.mutedText,
                              size: 12,
                              weight: 500,
                            ),
                          ),
                          const Spacer(),
                          if (entry.syncState == EntrySyncState.conflict)
                            Icon(
                              LucideIcons300.sparkles,
                              size: 13,
                              color: colors.warning,
                            )
                          else if (entry.attachmentIds.isNotEmpty)
                            Icon(
                              LucideIcons300.image,
                              size: 13,
                              color: colors.mutedText,
                            ),
                          if (entry.mood != null) ...[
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
                      const SizedBox(height: 4),
                      Text(
                        entry.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MemoirTypography.serif(
                          color: colors.primaryText,
                          size: 17,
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
                            size: 13,
                            height: 1.45,
                          ),
                        ),
                      ],
                      if (entry.tags.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: entry.tags.take(3).map((tag) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.accentSubtle,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tag,
                                style: MemoirTypography.sans(
                                  color: colors.isDark
                                      ? colors.accent
                                      : colors.primaryText,
                                  size: 10.5,
                                  weight: 600,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 22),
              child: MemoirDivider(opacity: 0.35),
            ),
          ],
        );
      },
    );
  }
}

class _DesktopEntryReader extends ConsumerStatefulWidget {
  const _DesktopEntryReader({
    required this.entry,
    required this.conflicts,
    required this.onEdit,
  });

  final JournalEntry entry;
  final List<SyncConflict> conflicts;
  final VoidCallback onEdit;

  @override
  ConsumerState<_DesktopEntryReader> createState() =>
      _DesktopEntryReaderState();
}

class _DesktopEntryReaderState extends ConsumerState<_DesktopEntryReader> {
  late QuillController _readController;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant _DesktopEntryReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.bodyDeltaJson != widget.entry.bodyDeltaJson) {
      _readController.dispose();
      _initController();
    }
  }

  void _initController() {
    try {
      final decoded =
          jsonDecode(widget.entry.bodyDeltaJson) as List<dynamic>;
      _readController = QuillController(
        document: Document.fromJson(decoded),
        selection: const TextSelection.collapsed(offset: 0),
        readOnly: true,
      );
    } catch (_) {
      _readController = QuillController.basic()..readOnly = true;
    }
  }

  @override
  void dispose() {
    _readController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final settings = ref.watch(appSettingsProvider);
    final date = MemoirDateFormats.fromDayKey(widget.entry.entryDate);
    final conflict = widget.conflicts
        .where((c) => c.entryId == widget.entry.id)
        .firstOrNull;

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 34),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: MemoirLayout.maxReadingWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    MemoirDateFormats.fullEditorialDateWithYear(date),
                    style: MemoirTypography.sans(
                      color: colors.mutedText,
                      size: 13,
                      weight: 500,
                    ),
                  ),
                  const Spacer(),
                  if (conflict != null) ...[
                    OutlinedButton(
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (_) =>
                              ConflictResolutionDialog(conflict: conflict),
                        );
                      },
                      child: const Text('Resolve conflict'),
                    ),
                    const SizedBox(width: 10),
                  ],
                  OutlinedButton.icon(
                    onPressed: widget.onEdit,
                    icon: const Icon(LucideIcons300.penLine, size: 15),
                    label: const Text('Edit'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (widget.entry.title != null &&
                  widget.entry.title!.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    widget.entry.title!,
                    style: MemoirTypography.serif(
                      color: colors.primaryText,
                      size: 28,
                      weight: 500,
                    ),
                  ),
                ),
              if (widget.entry.mood != null ||
                  widget.entry.tags.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (widget.entry.mood != null)
                      Text(
                        widget.entry.mood!.label,
                        style: MemoirTypography.sans(
                          color: colors.isDark
                              ? colors.accent
                              : colors.primaryText,
                          size: 12.5,
                          weight: 500,
                        ),
                      ),
                    ...widget.entry.tags.map(
                      (t) => Text(
                        '#$t',
                        style: MemoirTypography.sans(
                          color: colors.mutedText,
                          size: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              const MemoirDivider(opacity: 0.45),
              const SizedBox(height: 18),
              QuillEditor.basic(
                controller: _readController,
                config: QuillEditorConfig(
                  scrollable: false,
                  showCursor: false,
                  customStyles: DefaultStyles(
                    paragraph: DefaultTextBlockStyle(
                      settings.useSerifBody
                          ? MemoirTypography.serif(
                              color: colors.primaryText,
                              size: settings.journalFontSize,
                              weight: 400,
                              height: 1.72,
                            )
                          : MemoirTypography.sans(
                              color: colors.primaryText,
                              size: settings.journalFontSize,
                              weight: 400,
                              height: 1.7,
                            ),
                      const HorizontalSpacing(0, 0),
                      const VerticalSpacing(6, 10),
                      const VerticalSpacing(0, 0),
                      null,
                    ),
                  ),
                ),
              ),
              if (widget.entry.attachmentIds.isNotEmpty)
                _ReaderAttachments(entryId: widget.entry.id),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderAttachments extends ConsumerWidget {
  const _ReaderAttachments({required this.entryId});

  final String entryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attRepo = ref.watch(attachmentRepositoryProvider);
    final session = ref.watch(vaultProvider).session;
    if (attRepo == null || session == null) return const SizedBox.shrink();

    return FutureBuilder(
      future: attRepo.getAttachmentsForEntry(entryId),
      builder: (ctx, snap) {
        final items = snap.data ?? const [];
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: items.map((att) {
              return FutureBuilder(
                future: attRepo.decryptAttachmentBytes(
                  attachment: att,
                  session: session,
                ),
                builder: (ctx, bytesSnap) {
                  final bytes = bytesSnap.data;
                  if (bytes == null) return const SizedBox.shrink();
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(MemoirLayout.radiusMd),
                    child: Image.memory(
                      bytes,
                      width: 180,
                      height: 135,
                      fit: BoxFit.cover,
                    ),
                  );
                },
              );
            }).toList(),
          ),
        );
      },
    );
  }
}
