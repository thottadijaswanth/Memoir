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
import 'package:memoir/domain/models/goal_item.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/features/journal/writing_screen.dart';
import 'package:uuid/uuid.dart';

enum _GoalFilter {
  all('All'),
  active('Active'),
  completed('Completed'),
  paused('Paused');

  const _GoalFilter(this.label);
  final String label;
}

/// Dedicated Goals management view accessed from Entries, Calendar, or Home.
class GoalsScreen extends ConsumerStatefulWidget {
  const GoalsScreen({super.key, this.initialGoalId});

  final String? initialGoalId;

  @override
  ConsumerState<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends ConsumerState<GoalsScreen> {
  _GoalFilter _filter = _GoalFilter.all;
  String? _expandedGoalId;

  @override
  void initState() {
    super.initState();
    _expandedGoalId = widget.initialGoalId;
  }

  List<GoalItem> _applyFilter(List<GoalItem> goals) {
    return goals.where((g) {
      switch (_filter) {
        case _GoalFilter.all:
          return true;
        case _GoalFilter.active:
          return g.status == GoalStatus.inProgress ||
              g.status == GoalStatus.notStarted;
        case _GoalFilter.completed:
          return g.status == GoalStatus.completed;
        case _GoalFilter.paused:
          return g.status == GoalStatus.paused;
      }
    }).toList();
  }

  Future<void> _openEditor([GoalItem? existing]) async {
    final repo = ref.read(goalRepositoryProvider);
    if (repo == null) return;
    final saved = await showDialog<GoalItem>(
      context: context,
      builder: (_) => _GoalEditorDialog(existing: existing),
    );
    if (saved == null) return;
    await repo.createOrUpdateGoal(
      id: existing?.id,
      title: saved.title,
      description: saved.description,
      startDate: saved.startDate,
      targetDate: saved.targetDate,
      progressPercent: saved.progressPercent,
      milestones: saved.milestones,
      status: saved.status,
      reminderEnabled: saved.reminderEnabled,
    );
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _setStatus(GoalItem goal, GoalStatus nextStatus) async {
    final repo = ref.read(goalRepositoryProvider);
    if (repo == null) return;
    await repo.createOrUpdateGoal(
      id: goal.id,
      title: goal.title,
      description: goal.description,
      startDate: goal.startDate,
      targetDate: goal.targetDate,
      progressPercent:
          nextStatus == GoalStatus.completed ? 100 : goal.progressPercent,
      milestones: goal.milestones,
      status: nextStatus,
      reminderEnabled: goal.reminderEnabled,
    );
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _updateProgress(GoalItem goal, int progress) async {
    final repo = ref.read(goalRepositoryProvider);
    if (repo == null) return;
    var nextStatus = goal.status;
    if (progress >= 100) {
      nextStatus = GoalStatus.completed;
    } else if (goal.status == GoalStatus.notStarted && progress > 0) {
      nextStatus = GoalStatus.inProgress;
    } else if (goal.status == GoalStatus.completed && progress < 100) {
      nextStatus = GoalStatus.inProgress;
    }
    await repo.createOrUpdateGoal(
      id: goal.id,
      title: goal.title,
      description: goal.description,
      startDate: goal.startDate,
      targetDate: goal.targetDate,
      progressPercent: progress,
      milestones: goal.milestones,
      status: nextStatus,
      reminderEnabled: goal.reminderEnabled,
    );
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _toggleMilestone(GoalItem goal, GoalMilestone milestone) async {
    final repo = ref.read(goalRepositoryProvider);
    if (repo == null) return;
    await repo.toggleMilestone(goal.id, milestone.id);
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  Future<void> _confirmDelete(GoalItem goal) async {
    final colors = context.memoirColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete goal?'),
        content: Text(
          '"${goal.title}" will be removed from your active goals. Linked diary entries will be kept intact.',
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
    final repo = ref.read(goalRepositoryProvider);
    if (repo == null) return;
    await repo.softDeleteGoal(goal.id);
    ref.read(syncControllerProvider.notifier).scheduleDebouncedSync();
  }

  void _openWriteForGoal(GoalItem goal) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WritingScreen(
          initialTags: const [EntryCategories.goals],
          initialGoalIds: [goal.id],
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
    final goalsAsync = ref.watch(activeGoalsProvider);
    final entries = ref.watch(activeEntriesProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Goals'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(LucideIcons300.plus, size: 15),
              label: const Text('New goal'),
            ),
          ),
        ],
      ),
      body: goalsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load goals.')),
        data: (allGoals) {
          final filtered = _applyFilter(allGoals);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: MemoirLayout.maxCollectionWidth,
              ),
              child: ListView(
                padding: MemoirLayout.pagePadding(context),
                children: [
                  const EditorialPageHeader(
                    eyebrow: 'LONG-TERM INTENTIONS',
                    title: 'Your Goals',
                    subtitle:
                        'Define milestones, track progress steadily, and connect journal reflections.',
                  ),
                  const SizedBox(height: 18),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _GoalFilter.values.map((f) {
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
                      title: allGoals.isEmpty
                          ? 'No goals recorded yet'
                          : 'No goals match this view',
                      message: allGoals.isEmpty
                          ? 'Set a personal intention with milestones and optional diary reflections.'
                          : 'Switch filter or start a new goal.',
                      actionLabel: 'Create a goal',
                      actionIcon: LucideIcons300.plus,
                      onAction: () => _openEditor(),
                    )
                  else
                    ...filtered.map((goal) {
                      final linkedEntries = entries
                          .where((e) => e.linkedGoalIds.contains(goal.id))
                          .toList();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _GoalCard(
                          goal: goal,
                          linkedEntries: linkedEntries,
                          expanded: _expandedGoalId == goal.id,
                          onToggleExpand: () => setState(() {
                            _expandedGoalId =
                                _expandedGoalId == goal.id ? null : goal.id;
                          }),
                          onEdit: () => _openEditor(goal),
                          onDelete: () => _confirmDelete(goal),
                          onStatusChange: (status) => _setStatus(goal, status),
                          onProgressChanged: (pct) =>
                              _updateProgress(goal, pct),
                          onToggleMilestone: (m) => _toggleMilestone(goal, m),
                          onWriteEntry: () => _openWriteForGoal(goal),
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

class _GoalCard extends StatelessWidget {
  const _GoalCard({
    required this.goal,
    required this.linkedEntries,
    required this.expanded,
    required this.onToggleExpand,
    required this.onEdit,
    required this.onDelete,
    required this.onStatusChange,
    required this.onProgressChanged,
    required this.onToggleMilestone,
    required this.onWriteEntry,
    required this.onOpenEntry,
    required this.colors,
  });

  final GoalItem goal;
  final List<JournalEntry> linkedEntries;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<GoalStatus> onStatusChange;
  final ValueChanged<int> onProgressChanged;
  final ValueChanged<GoalMilestone> onToggleMilestone;
  final VoidCallback onWriteEntry;
  final ValueChanged<JournalEntry> onOpenEntry;
  final MemoirColors colors;

  Color _statusColor() {
    switch (goal.status) {
      case GoalStatus.completed:
        return colors.success;
      case GoalStatus.inProgress:
        return colors.isDark ? colors.accent : colors.primaryText;
      case GoalStatus.paused:
        return colors.bronze;
      case GoalStatus.notStarted:
        return colors.mutedText;
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = goal.effectiveProgress;
    final statusColor = _statusColor();
    return EditorialCard(
      onTap: onToggleExpand,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            goal.status.label,
                            style: MemoirTypography.sans(
                              color: statusColor,
                              size: 11,
                              weight: 600,
                            ),
                          ),
                        ),
                        if (goal.reminderEnabled) ...[
                          const SizedBox(width: 8),
                          Icon(
                            LucideIcons300.bell,
                            size: 13,
                            color: colors.bronze,
                          ),
                        ],
                        if (goal.targetDate != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            'Target ${MemoirDateFormats.shortMonthDayYear(MemoirDateFormats.fromDayKey(goal.targetDate!))}',
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      goal.title,
                      style: MemoirTypography.serif(
                        color: colors.primaryText,
                        size: 20,
                        weight: 500,
                      ),
                    ),
                    if (goal.description != null &&
                        goal.description!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        goal.description!,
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
                    case 'complete':
                      onStatusChange(GoalStatus.completed);
                    case 'pause':
                      onStatusChange(GoalStatus.paused);
                    case 'resume':
                      onStatusChange(GoalStatus.inProgress);
                    case 'write':
                      onWriteEntry();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit goal')),
                  if (goal.status != GoalStatus.completed)
                    const PopupMenuItem(
                      value: 'complete',
                      child: Text('Mark completed'),
                    ),
                  if (goal.status == GoalStatus.inProgress ||
                      goal.status == GoalStatus.notStarted)
                    const PopupMenuItem(
                      value: 'pause',
                      child: Text('Pause goal'),
                    ),
                  if (goal.status == GoalStatus.paused ||
                      goal.status == GoalStatus.completed)
                    const PopupMenuItem(
                      value: 'resume',
                      child: Text('Resume goal'),
                    ),
                  const PopupMenuItem(
                    value: 'write',
                    child: Text('Write linked entry'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete goal'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: EditorialProgressBar(
                  percent: progress,
                  useBronze: goal.status == GoalStatus.paused,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$progress%',
                style: MemoirTypography.sans(
                  color: colors.secondaryText,
                  size: 12.5,
                  weight: 600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                goal.milestones.isEmpty
                    ? 'Started ${MemoirDateFormats.shortMonthDayYear(MemoirDateFormats.fromDayKey(goal.startDate))}'
                    : '${goal.completedMilestonesCount}/${goal.milestones.length} milestones',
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
            const SizedBox(height: 14),
            const MemoirDivider(opacity: 0.45),
            const SizedBox(height: 12),
            if (goal.milestones.isEmpty) ...[
              Row(
                children: [
                  Text(
                    'Adjust progress',
                    style: MemoirTypography.sans(
                      color: colors.secondaryText,
                      size: 12.5,
                      weight: 500,
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: progress.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      label: '$progress%',
                      onChanged: (v) => onProgressChanged(v.round()),
                    ),
                  ),
                ],
              ),
            ] else ...[
              Text(
                'MILESTONES',
                style: MemoirTypography.eyebrow(color: colors.mutedText),
              ),
              const SizedBox(height: 8),
              ...goal.milestones.map(
                (m) => InkWell(
                  onTap: () => onToggleMilestone(m),
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusXs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          m.isCompleted
                              ? LucideIcons300.circleCheck
                              : LucideIcons300.circle,
                          size: 17,
                          color: m.isCompleted
                              ? colors.success
                              : colors.mutedText,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            m.title,
                            style: MemoirTypography.sans(
                              color: m.isCompleted
                                  ? colors.mutedText
                                  : colors.primaryText,
                              size: 13.5,
                            ).copyWith(
                              decoration: m.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                        if (m.targetDate != null)
                          Text(
                            MemoirDateFormats.shortMonthDay(
                              MemoirDateFormats.fromDayKey(m.targetDate!),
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
            ],
            const SizedBox(height: 12),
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
                'No journal entries linked to this goal yet.',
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

class _GoalEditorDialog extends StatefulWidget {
  const _GoalEditorDialog({this.existing});

  final GoalItem? existing;

  @override
  State<_GoalEditorDialog> createState() => _GoalEditorDialogState();
}

class _GoalEditorDialogState extends State<_GoalEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _milestoneCtrl;
  late String _startDate;
  String? _targetDate;
  late GoalStatus _status;
  late int _progress;
  late bool _reminderEnabled;
  late List<GoalMilestone> _milestones;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _milestoneCtrl = TextEditingController();
    _startDate = e?.startDate ?? MemoirDateFormats.toDayKey(DateTime.now());
    _targetDate = e?.targetDate;
    _status = e?.status ?? GoalStatus.inProgress;
    _progress = e?.progressPercent ?? 0;
    _reminderEnabled = e?.reminderEnabled ?? false;
    _milestones = List<GoalMilestone>.from(e?.milestones ?? const []);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _milestoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isTarget}) async {
    final current = isTarget
        ? (_targetDate != null
            ? MemoirDateFormats.fromDayKey(_targetDate!)
            : DateTime.now().add(const Duration(days: 30)))
        : MemoirDateFormats.fromDayKey(_startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      final key = MemoirDateFormats.toDayKey(picked);
      if (isTarget) {
        _targetDate = key;
      } else {
        _startDate = key;
      }
    });
  }

  void _addMilestone() {
    final text = _milestoneCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _milestones.add(GoalMilestone(id: const Uuid().v4(), title: text));
      _milestoneCtrl.clear();
      _syncProgressFromMilestones();
    });
  }

  void _syncProgressFromMilestones() {
    if (_milestones.isEmpty) return;
    final done = _milestones.where((m) => m.isCompleted).length;
    _progress = ((done / _milestones.length) * 100).round().clamp(0, 100);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return AlertDialog(
      title: Text(widget.existing == null ? 'New goal' : 'Edit goal'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Goal title',
                    hintText: 'e.g. Write 100 morning pages',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a title' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<GoalStatus>(
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: GoalStatus.values
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.label)),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      _status = val;
                      if (val == GoalStatus.completed) _progress = 100;
                    });
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(isTarget: false),
                        icon: const Icon(LucideIcons300.calendar, size: 14),
                        label: Text('Start: $_startDate'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickDate(isTarget: true),
                        icon: const Icon(LucideIcons300.flag, size: 14),
                        label: Text(_targetDate ?? 'Target date'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_milestones.isEmpty) ...[
                  Text(
                    'Progress: $_progress%',
                    style: MemoirTypography.sans(
                      color: colors.secondaryText,
                      size: 12.5,
                    ),
                  ),
                  Slider(
                    value: _progress.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    onChanged: (v) => setState(() => _progress = v.round()),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Milestones',
                  style: MemoirTypography.sans(
                    color: colors.secondaryText,
                    size: 12.5,
                    weight: 600,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _milestoneCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Add milestone step',
                          isDense: true,
                        ),
                        onSubmitted: (_) => _addMilestone(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _addMilestone,
                      icon: const Icon(LucideIcons300.plus, size: 18),
                    ),
                  ],
                ),
                if (_milestones.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ..._milestones.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final m = entry.value;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Checkbox(
                        value: m.isCompleted,
                        onChanged: (checked) {
                          setState(() {
                            _milestones[idx] = m.copyWith(
                              isCompleted: checked ?? false,
                            );
                            _syncProgressFromMilestones();
                          });
                        },
                      ),
                      title: Text(m.title),
                      trailing: IconButton(
                        icon: const Icon(LucideIcons300.x, size: 15),
                        onPressed: () {
                          setState(() {
                            _milestones.removeAt(idx);
                            _syncProgressFromMilestones();
                          });
                        },
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 4),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _reminderEnabled,
                  title: const Text('Goal reminder'),
                  onChanged: (v) => setState(() => _reminderEnabled = v),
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
              GoalItem(
                id: widget.existing?.id ?? const Uuid().v4(),
                title: _titleCtrl.text.trim(),
                description: _descCtrl.text.trim().isEmpty
                    ? null
                    : _descCtrl.text.trim(),
                startDate: _startDate,
                targetDate: _targetDate,
                progressPercent: _progress,
                milestones: _milestones,
                status: _status,
                reminderEnabled: _reminderEnabled,
                createdAtUtc: widget.existing?.createdAtUtc ?? now,
                updatedAtUtc: now,
              ),
            );
          },
          child: const Text('Save goal'),
        ),
      ],
    );
  }
}
