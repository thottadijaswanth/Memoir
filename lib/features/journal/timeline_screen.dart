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
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/sync_conflict.dart';
import 'package:memoir/features/journal/conflict_dialog.dart';
import 'package:memoir/security/lock/vault_controller.dart';

/// Chronological journal archive with adaptive Windows split-view reading pane.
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
  String? _selectedTag;
  String? _selectedEntryId;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final entriesAsync = ref.watch(activeEntriesProvider);
    final deletedAsync = ref.watch(deletedEntriesProvider);
    final conflictsAsync = ref.watch(unresolvedConflictsProvider);
    final allEntries = entriesAsync.value ?? const <JournalEntry>[];
    final deletedEntries = deletedAsync.value ?? const <JournalEntry>[];
    final conflicts = conflictsAsync.value ?? const <SyncConflict>[];

    final tags = <String>{};
    for (final e in allEntries) {
      tags.addAll(e.tags);
    }
    final sortedTags = tags.toList()..sort();

    final filtered = _selectedTag == null
        ? allEntries
        : allEntries.where((e) => e.tags.contains(_selectedTag)).toList();

    final isWide = MediaQuery.sizeOf(context).width >= 940;
    JournalEntry? activeSelection;
    if (isWide && filtered.isNotEmpty) {
      activeSelection = filtered.firstWhere(
        (e) => e.id == _selectedEntryId,
        orElse: () => filtered.first,
      );
    }

    return Column(
      children: [
        // Header bar
        Padding(
          padding: EdgeInsets.fromLTRB(
            MemoirLayout.isMobile(context) ? 20 : 28,
            20,
            MemoirLayout.isMobile(context) ? 14 : 24,
            10,
          ),
          child: Row(
            children: [
              Text(
                'Journal',
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 26,
                  weight: 500,
                ),
              ),
              const Spacer(),
              if (deletedEntries.isNotEmpty)
                TextButton.icon(
                  onPressed: () =>
                      _showDeletedSheet(context, deletedEntries),
                  icon: Icon(
                    LucideIcons300.trash2,
                    size: 15,
                    color: colors.mutedText,
                  ),
                  label: Text('Trash (${deletedEntries.length})'),
                ),
              if (MemoirLayout.isMobile(context))
                IconButton(
                  tooltip: 'Search',
                  onPressed: widget.onOpenSearch,
                  icon: const Icon(LucideIcons300.search, size: 19),
                ),
              IconButton(
                tooltip: 'New entry',
                onPressed: widget.onWriteNew,
                icon: Icon(LucideIcons300.penLine, size: 19, color: colors.accent),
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

        if (sortedTags.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(
                horizontal: MemoirLayout.isMobile(context) ? 20 : 28,
              ),
              children: [
                _TagFilterPill(
                  label: 'All',
                  selected: _selectedTag == null,
                  onTap: () => setState(() => _selectedTag = null),
                ),
                ...sortedTags.map(
                  (t) => _TagFilterPill(
                    label: '#$t',
                    selected: _selectedTag == t,
                    onTap: () => setState(
                      () => _selectedTag = _selectedTag == t ? null : t,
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

  void _showDeletedSheet(BuildContext context, List<JournalEntry> deleted) {
    final colors = context.memoirColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Recently Deleted',
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 20,
                  weight: 500,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: deleted.length,
                  separatorBuilder: (_, _) => const MemoirDivider(opacity: 0.4),
                  itemBuilder: (_, idx) {
                    final e = deleted[idx];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        e.displayTitle,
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
                      trailing: Wrap(
                        spacing: 6,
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
                            onPressed: () async {
                              await ref
                                  .read(journalRepositoryProvider)
                                  ?.permanentlyDeleteEntry(e.id);
                            },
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

class _TagFilterPill extends StatelessWidget {
  const _TagFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? colors.accentSubtle : colors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? colors.accent : colors.divider,
            ),
          ),
          child: Text(
            label,
            style: MemoirTypography.sans(
              color: selected ? colors.accent : colors.secondaryText,
              size: 12,
              weight: selected ? 600 : 400,
            ),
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
                            MemoirDateFormats.shortMonthDay(date),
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
                          color: colors.accent,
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
