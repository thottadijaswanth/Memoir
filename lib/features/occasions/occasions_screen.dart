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
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/features/journal/writing_screen.dart';
import 'package:uuid/uuid.dart';

enum _OccasionFilter {
  upcoming('Upcoming'),
  past('Past'),
  all('All');

  const _OccasionFilter(this.label);
  final String label;
}

/// Dedicated Occasions management view for birthdays, anniversaries, and special dates.
class OccasionsScreen extends ConsumerStatefulWidget {
  const OccasionsScreen({super.key, this.initialOccasionId});

  final String? initialOccasionId;

  @override
  ConsumerState<OccasionsScreen> createState() => _OccasionsScreenState();
}

class _OccasionsScreenState extends ConsumerState<OccasionsScreen> {
  _OccasionFilter _filter = _OccasionFilter.upcoming;
  String? _expandedOccasionId;

  @override
  void initState() {
    super.initState();
    _expandedOccasionId = widget.initialOccasionId;
  }

  List<OccasionItem> _applyFilter(List<OccasionItem> items) {
    final now = DateTime.now();
    final filtered = items.where((o) {
      switch (_filter) {
        case _OccasionFilter.upcoming:
          return o.isUpcoming(now);
        case _OccasionFilter.past:
          return !o.isUpcoming(now);
        case _OccasionFilter.all:
          return true;
      }
    }).toList();

    filtered.sort((a, b) {
      final na = a.nextOccurrenceOnOrAfter(now);
      final nb = b.nextOccurrenceOnOrAfter(now);
      if (na != null && nb != null) return na.compareTo(nb);
      if (na != null) return -1;
      if (nb != null) return 1;
      return b.occasionDate.compareTo(a.occasionDate);
    });
    return filtered;
  }

  Future<void> _openEditor([OccasionItem? existing]) async {
    final repo = ref.read(occasionRepositoryProvider);
    if (repo == null) return;
    final saved = await showDialog<OccasionItem>(
      context: context,
      builder: (_) => _OccasionEditorDialog(existing: existing),
    );
    if (saved == null) return;
    await repo.createOrUpdateOccasion(
      id: existing?.id,
      name: saved.name,
      occasionDate: saved.occasionDate,
      occasionType: saved.occasionType,
      description: saved.description,
      recurrence: saved.recurrence,
      reminderEnabled: saved.reminderEnabled,
      reminderDaysBefore: saved.reminderDaysBefore,
    );
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _confirmDelete(OccasionItem occasion) async {
    final colors = context.memoirColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete occasion?'),
        content: Text(
          '"${occasion.name}" will be removed from your saved occasions. Linked diary entries remain untouched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: colors.error),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final repo = ref.read(occasionRepositoryProvider);
    if (repo == null) return;
    await repo.softDeleteOccasion(occasion.id);
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  void _openWriteForOccasion(OccasionItem occasion) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WritingScreen(
          initialTags: const [EntryCategories.occasions],
          initialOccasionIds: [occasion.id],
        ),
      ),
    );
  }

  void _openEntry(JournalEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WritingScreen(existingEntry: entry),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final occasionsAsync = ref.watch(activeOccasionsProvider);
    final entries = ref.watch(activeEntriesProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Occasions'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(LucideIcons300.plus, size: 15),
              label: const Text('New occasion'),
            ),
          ),
        ],
      ),
      body: occasionsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const Center(child: Text('Could not load occasions.')),
        data: (allOccasions) {
          final filtered = _applyFilter(allOccasions);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: MemoirLayout.maxCollectionWidth,
              ),
              child: ListView(
                padding: MemoirLayout.pagePadding(context),
                children: [
                  const EditorialPageHeader(
                    eyebrow: 'MILESTONES & KEEPSAKES',
                    title: 'Occasions',
                    subtitle:
                        'Birthdays, anniversaries, and days worth returning to each year.',
                  ),
                  const SizedBox(height: 18),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _OccasionFilter.values.map((f) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: EditorialChip(
                            label: f.label,
                            selected: _filter == f,
                            onTap: () => setState(() => _filter = f),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (filtered.isEmpty)
                    EditorialEmptyState(
                      title: allOccasions.isEmpty
                          ? 'No occasions recorded yet'
                          : 'No ${_filter.label.toLowerCase()} occasions',
                      message: allOccasions.isEmpty
                          ? 'Save birthdays, anniversaries, and personal milestones.'
                          : 'Switch view or add a meaningful date.',
                      actionLabel: 'Add occasion',
                      actionIcon: LucideIcons300.plus,
                      onAction: () => _openEditor(),
                    )
                  else
                    ...filtered.map((occasion) {
                      final linkedEntries = entries
                          .where(
                            (e) => e.linkedOccasionIds.contains(occasion.id),
                          )
                          .toList();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _OccasionCard(
                          occasion: occasion,
                          linkedEntries: linkedEntries,
                          expanded: _expandedOccasionId == occasion.id,
                          onToggleExpand: () => setState(() {
                            _expandedOccasionId =
                                _expandedOccasionId == occasion.id
                                    ? null
                                    : occasion.id;
                          }),
                          onEdit: () => _openEditor(occasion),
                          onDelete: () => _confirmDelete(occasion),
                          onWriteEntry: () => _openWriteForOccasion(occasion),
                          onOpenEntry: _openEntry,
                          colors: colors,
                        ),
                      );
                    }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OccasionCard extends StatelessWidget {
  const _OccasionCard({
    required this.occasion,
    required this.linkedEntries,
    required this.expanded,
    required this.onToggleExpand,
    required this.onEdit,
    required this.onDelete,
    required this.onWriteEntry,
    required this.onOpenEntry,
    required this.colors,
  });

  final OccasionItem occasion;
  final List<JournalEntry> linkedEntries;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onWriteEntry;
  final ValueChanged<JournalEntry> onOpenEntry;
  final MemoirColors colors;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final nextDate = occasion.nextOccurrenceOnOrAfter(now);
    final displayDate = nextDate ?? occasion.baseDate;

    return EditorialCard(
      onTap: onToggleExpand,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: colors.bronzeSubtle,
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
                  border: Border.all(
                    color: colors.bronze.withValues(alpha: 0.35),
                    width: 0.9,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      MemoirDateFormats.shortMonthDay(displayDate)
                          .split(' ')
                          .first
                          .toUpperCase(),
                      style: MemoirTypography.sans(
                        color: colors.bronze,
                        size: 10,
                        weight: 700,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      '${displayDate.day}',
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: 18,
                        weight: 600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentSubtle,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            occasion.occasionType.label,
                            style: MemoirTypography.sans(
                              color: colors.isDark
                                  ? colors.accent
                                  : colors.primaryText,
                              size: 11,
                              weight: 600,
                            ),
                          ),
                        ),
                        if (occasion.recurrence == OccasionRecurrence.yearly)
                          Text(
                            'Yearly',
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 11.5,
                              weight: 500,
                            ),
                          ),
                        if (nextDate != null)
                          Text(
                            MemoirDateFormats.relativeFutureDays(nextDate, now),
                            style: MemoirTypography.sans(
                              color: colors.bronze,
                              size: 11.5,
                              weight: 600,
                            ),
                          ),
                        if (occasion.reminderEnabled)
                          Icon(
                            LucideIcons300.bell,
                            size: 13,
                            color: colors.bronze,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      occasion.name,
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: 19,
                        weight: 500,
                      ),
                    ),
                    if (occasion.description != null &&
                        occasion.description!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        occasion.description!,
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
              PopupMenuButton<String>(
                icon: Icon(
                  LucideIcons300.ellipsisVertical,
                  size: 18,
                  color: colors.mutedText,
                ),
                onSelected: (action) {
                  switch (action) {
                    case 'edit':
                      onEdit();
                    case 'write':
                      onWriteEntry();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit occasion')),
                  PopupMenuItem(
                    value: 'write',
                    child: Text('Write linked entry'),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete occasion'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                MemoirDateFormats.fullEditorialDateWithYear(displayDate),
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 12,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${linkedEntries.length} ${linkedEntries.length == 1 ? 'entry' : 'entries'}',
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 12,
                ),
              ),
              const Spacer(),
              Icon(
                expanded ? LucideIcons300.chevronUp : LucideIcons300.chevronDown,
                size: 16,
                color: colors.mutedText,
              ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 12),
            const MemoirDivider(opacity: 0.45),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'LINKED DIARY ENTRIES',
                  style: MemoirTypography.eyebrow(color: colors.mutedText),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: onWriteEntry,
                  icon: const Icon(LucideIcons300.penLine, size: 13),
                  label: const Text('Write entry'),
                ),
              ],
            ),
            if (linkedEntries.isEmpty)
              Text(
                'No journal entries linked to this occasion yet.',
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 12.5,
                ),
              )
            else
              ...linkedEntries.take(5).map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: InkWell(
                    onTap: () => onOpenEntry(entry),
                    borderRadius: BorderRadius.circular(MemoirLayout.radiusXs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons300.bookOpen,
                            size: 14,
                            color: colors.accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MemoirTypography.sans(
                                color: colors.primaryText,
                                size: 13,
                                weight: 500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            MemoirDateFormats.shortMonthDayYear(
                              MemoirDateFormats.fromDayKey(entry.entryDate),
                            ),
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _OccasionEditorDialog extends StatefulWidget {
  const _OccasionEditorDialog({this.existing});

  final OccasionItem? existing;

  @override
  State<_OccasionEditorDialog> createState() => _OccasionEditorDialogState();
}

class _OccasionEditorDialogState extends State<_OccasionEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late String _occasionDate;
  late OccasionType _type;
  late OccasionRecurrence _recurrence;
  late bool _reminderEnabled;
  late int _reminderDaysBefore;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _occasionDate =
        e?.occasionDate ?? MemoirDateFormats.toDayKey(DateTime.now());
    _type = e?.occasionType ?? OccasionType.personal;
    _recurrence = e?.recurrence ?? OccasionRecurrence.none;
    _reminderEnabled = e?.reminderEnabled ?? false;
    _reminderDaysBefore = e?.reminderDaysBefore ?? 1;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = MemoirDateFormats.fromDayKey(_occasionDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(1920),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() => _occasionDate = MemoirDateFormats.toDayKey(picked));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New occasion' : 'Edit occasion'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Occasion name',
                    hintText: "e.g. Mom's Birthday",
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<OccasionType>(
                        initialValue: _type,
                        decoration: const InputDecoration(labelText: 'Type'),
                        items: OccasionType.values
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(t.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _type = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<OccasionRecurrence>(
                        initialValue: _recurrence,
                        decoration:
                            const InputDecoration(labelText: 'Recurrence'),
                        items: OccasionRecurrence.values
                            .map(
                              (r) => DropdownMenuItem(
                                value: r,
                                child: Text(r.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _recurrence = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(LucideIcons300.calendar, size: 14),
                  label: Text('Date: $_occasionDate'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _reminderEnabled,
                  title: const Text('In-app reminder'),
                  onChanged: (v) => setState(() => _reminderEnabled = v),
                ),
                if (_reminderEnabled)
                  DropdownButtonFormField<int>(
                    initialValue: _reminderDaysBefore,
                    decoration: const InputDecoration(labelText: 'Remind me'),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('On the day')),
                      DropdownMenuItem(value: 1, child: Text('1 day before')),
                      DropdownMenuItem(value: 3, child: Text('3 days before')),
                      DropdownMenuItem(value: 7, child: Text('1 week before')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _reminderDaysBefore = v);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            final now = DateTime.now().toUtc();
            Navigator.of(context).pop(
              OccasionItem(
                id: widget.existing?.id ?? const Uuid().v4(),
                name: _nameCtrl.text.trim(),
                occasionDate: _occasionDate,
                occasionType: _type,
                description: _descCtrl.text.trim().isEmpty
                    ? null
                    : _descCtrl.text.trim(),
                recurrence: _recurrence,
                reminderEnabled: _reminderEnabled,
                reminderDaysBefore: _reminderDaysBefore,
                createdAtUtc: widget.existing?.createdAtUtc ?? now,
                updatedAtUtc: now,
              ),
            );
          },
          child: const Text('Save occasion'),
        ),
      ],
    );
  }
}
