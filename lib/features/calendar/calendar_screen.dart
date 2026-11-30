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
import 'package:memoir/domain/models/occasion_item.dart';
import 'package:memoir/features/goals/goals_screen.dart';
import 'package:memoir/features/occasions/occasions_screen.dart';

enum _CalendarMode { month, agenda }

class _DayMarkers {
  const _DayMarkers({
    this.entryCount = 0,
    this.occasionCount = 0,
    this.goalEventCount = 0,
  });

  final int entryCount;
  final int occasionCount;
  final int goalEventCount;
}

/// Editorial monthly calendar & chronological agenda tracking diary entries,
/// meaningful occasions, and goal milestones/target dates.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({
    super.key,
    required this.onOpenEntry,
    required this.onWriteForDate,
  });

  final void Function(JournalEntry entry) onOpenEntry;
  final void Function(String entryDateKey) onWriteForDate;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _visibleMonth;
  late String _selectedDateKey;
  _CalendarMode _mode = _CalendarMode.month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month, 1);
    _selectedDateKey = MemoirDateFormats.toDayKey(now);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(
        _visibleMonth.year,
        _visibleMonth.month + delta,
        1,
      );
    });
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _visibleMonth = DateTime(now.year, now.month, 1);
      _selectedDateKey = MemoirDateFormats.toDayKey(now);
    });
  }

  Future<void> _pickYearMonth() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _visibleMonth,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (picked != null && mounted) {
      setState(() {
        _visibleMonth = DateTime(picked.year, picked.month, 1);
        _selectedDateKey = MemoirDateFormats.toDayKey(picked);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final entries =
        ref.watch(activeEntriesProvider).value ?? const <JournalEntry>[];
    final goals = ref.watch(activeGoalsProvider).value ?? const <GoalItem>[];
    final occasions =
        ref.watch(activeOccasionsProvider).value ?? const <OccasionItem>[];

    final daysInMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final markersByDay = <String, _DayMarkers>{};

    void increment(String key, {int entriesDelta = 0, int occDelta = 0, int goalDelta = 0}) {
      final cur = markersByDay[key] ?? const _DayMarkers();
      markersByDay[key] = _DayMarkers(
        entryCount: cur.entryCount + entriesDelta,
        occasionCount: cur.occasionCount + occDelta,
        goalEventCount: cur.goalEventCount + goalDelta,
      );
    }

    for (final e in entries) {
      increment(e.entryDate, entriesDelta: 1);
    }
    for (var d = 1; d <= daysInMonth; d++) {
      final key = MemoirDateFormats.dayKeyFromYmd(
        _visibleMonth.year,
        _visibleMonth.month,
        d,
      );
      final occMatches = occasions.where((o) => o.occursOnDayKey(key)).length;
      if (occMatches > 0) increment(key, occDelta: occMatches);
    }
    for (final g in goals) {
      if (g.targetDate != null) increment(g.targetDate!, goalDelta: 1);
      for (final m in g.milestones) {
        if (m.targetDate != null) increment(m.targetDate!, goalDelta: 1);
      }
    }

    final dayEntries =
        entries.where((e) => e.entryDate == _selectedDateKey).toList()
          ..sort((a, b) => b.createdAtUtc.compareTo(a.createdAtUtc));
    final dayOccasions =
        occasions.where((o) => o.occursOnDayKey(_selectedDateKey)).toList();
    final dayGoals = goals.where((g) {
      if (g.targetDate == _selectedDateKey) return true;
      return g.milestones.any((m) => m.targetDate == _selectedDateKey);
    }).toList();

    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final headerControls = Padding(
      padding: EdgeInsets.fromLTRB(
        isWide ? 36 : 20,
        isWide ? 24 : 16,
        isWide ? 36 : 20,
        8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Calendar',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MemoirTypography.serif(
                    color: colors.primaryText,
                    size: 26,
                    weight: 500,
                  ),
                ),
              ),
              if (_mode == _CalendarMode.month)
                OutlinedButton(
                  onPressed: _jumpToToday,
                  child: const Text('Today'),
                ),
              if (isWide) ...[
                const SizedBox(width: 10),
                SegmentedButton<_CalendarMode>(
                  segments: const [
                    ButtonSegment(
                      value: _CalendarMode.month,
                      label: Text('Month'),
                      icon: Icon(LucideIcons300.calendar, size: 14),
                    ),
                    ButtonSegment(
                      value: _CalendarMode.agenda,
                      label: Text('Agenda'),
                      icon: Icon(LucideIcons300.list, size: 14),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
              ],
            ],
          ),
          if (!isWide) ...[
            const SizedBox(height: 10),
            SegmentedButton<_CalendarMode>(
              segments: const [
                ButtonSegment(
                  value: _CalendarMode.month,
                  label: Text('Month'),
                  icon: Icon(LucideIcons300.calendar, size: 14),
                ),
                ButtonSegment(
                  value: _CalendarMode.agenda,
                  label: Text('Agenda'),
                  icon: Icon(LucideIcons300.list, size: 14),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
          ],
        ],
      ),
    );

    if (_mode == _CalendarMode.agenda) {
      return Column(
        children: [
          headerControls,
          const MemoirDivider(opacity: 0.45),
          Expanded(
            child: _AgendaListView(
              occasionsCount: occasions.length,
              goalsCount: goals.length,
            ),
          ),
        ],
      );
    }

    final calendarPanel = _buildCalendarGrid(colors, markersByDay);
    final dayPanel = _buildSelectedDayPanel(
      colors,
      dayEntries,
      dayOccasions,
      dayGoals,
    );

    if (isWide) {
      return Column(
        children: [
          headerControls,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(36, 12, 36, 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: calendarPanel,
                      ),
                    ),
                  ),
                  const SizedBox(width: 40),
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(child: dayPanel),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        headerControls,
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                calendarPanel,
                const SizedBox(height: 22),
                const MemoirDivider(opacity: 0.55),
                const SizedBox(height: 18),
                dayPanel,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarGrid(
    MemoirColors colors,
    Map<String, _DayMarkers> markersByDay,
  ) {
    final firstWeekday = _visibleMonth.weekday % 7; // Sunday = 0
    final daysInMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final todayKey = MemoirDateFormats.toDayKey(DateTime.now());
    const weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            InkWell(
              onTap: _pickYearMonth,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Text(
                  MemoirDateFormats.monthYear(_visibleMonth),
                  style: MemoirTypography.serif(
                    color: colors.primaryText,
                    size: 22,
                    weight: 500,
                  ),
                ),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(LucideIcons300.chevronLeft, size: 19),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: () => _shiftMonth(1),
              icon: const Icon(LucideIcons300.chevronRight, size: 19),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: weekdays
              .map(
                (w) => Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: MemoirTypography.sans(
                        color: colors.mutedText,
                        size: 11.5,
                        weight: 500,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: firstWeekday + daysInMonth,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.05,
          ),
          itemBuilder: (ctx, index) {
            if (index < firstWeekday) return const SizedBox.shrink();
            final day = index - firstWeekday + 1;
            final date = DateTime(_visibleMonth.year, _visibleMonth.month, day);
            final key = MemoirDateFormats.toDayKey(date);
            final isSelected = key == _selectedDateKey;
            final isToday = key == todayKey;
            final markers = markersByDay[key] ?? const _DayMarkers();

            return InkWell(
              onTap: () => setState(() => _selectedDateKey = key),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                decoration: BoxDecoration(
                  color: isSelected ? colors.accentSubtle : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(color: colors.accent)
                      : isToday
                          ? Border.all(color: colors.bronze)
                          : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: MemoirTypography.sans(
                        color: isSelected
                            ? (colors.isDark
                                ? colors.accent
                                : colors.primaryText)
                            : isToday
                                ? colors.primaryText
                                : colors.secondaryText,
                        size: 13.5,
                        weight: isSelected || isToday ? 600 : 400,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (markers.entryCount > 0)
                          _DayDot(color: colors.accent),
                        if (markers.occasionCount > 0)
                          _DayDot(color: colors.bronze),
                        if (markers.goalEventCount > 0)
                          _DayDot(color: colors.success),
                        if (markers.entryCount == 0 &&
                            markers.occasionCount == 0 &&
                            markers.goalEventCount == 0)
                          const SizedBox(height: 5),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _LegendItem(color: colors.accent, label: 'Diary entries'),
            _LegendItem(color: colors.bronze, label: 'Occasions'),
            _LegendItem(color: colors.success, label: 'Goal targets'),
          ],
        ),
      ],
    );
  }

  Widget _buildSelectedDayPanel(
    MemoirColors colors,
    List<JournalEntry> dayEntries,
    List<OccasionItem> dayOccasions,
    List<GoalItem> dayGoals,
  ) {
    final selectedDate = MemoirDateFormats.fromDayKey(_selectedDateKey);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                MemoirDateFormats.fullEditorialDateWithYear(selectedDate),
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 20,
                  weight: 500,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => widget.onWriteForDate(_selectedDateKey),
              icon: const Icon(LucideIcons300.plus, size: 15),
              label: const Text('New entry'),
            ),
          ],
        ),
        if (dayOccasions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'OCCASIONS',
            style: MemoirTypography.eyebrow(color: colors.bronze),
          ),
          const SizedBox(height: 8),
          ...dayOccasions.map(
            (occ) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: EditorialCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        OccasionsScreen(initialOccasionId: occ.id),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons300.sparkles,
                      size: 15,
                      color: colors.bronze,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            occ.name,
                            style: MemoirTypography.serif(
                              color: colors.primaryText,
                              size: 16,
                              weight: 500,
                            ),
                          ),
                          Text(
                            occ.occasionType.label,
                            style: MemoirTypography.sans(
                              color: colors.mutedText,
                              size: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(LucideIcons300.chevronRight, size: 15),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (dayGoals.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'GOAL MILESTONES & TARGETS',
            style: MemoirTypography.eyebrow(color: colors.success),
          ),
          const SizedBox(height: 8),
          ...dayGoals.map(
            (goal) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: EditorialCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GoalsScreen(initialGoalId: goal.id),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons300.target,
                      size: 15,
                      color: colors.success,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        goal.title,
                        style: MemoirTypography.sans(
                          color: colors.primaryText,
                          size: 13.5,
                          weight: 500,
                        ),
                      ),
                    ),
                    Text(
                      '${goal.effectiveProgress}%',
                      style: MemoirTypography.sans(
                        color: colors.mutedText,
                        size: 12,
                        weight: 600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (dayEntries.isEmpty && dayOccasions.isEmpty && dayGoals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No entries, occasions, or goal dates recorded for this day.',
              style: MemoirTypography.sans(color: colors.mutedText, size: 14),
            ),
          )
        else if (dayEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No diary entries written for this day.',
              style: MemoirTypography.sans(color: colors.mutedText, size: 13.5),
            ),
          )
        else
          ...dayEntries.map(
            (entry) => Column(
              children: [
                InkWell(
                  onTap: () => widget.onOpenEntry(entry),
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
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
                              if (entry.tags.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  children: entry.tags
                                      .take(3)
                                      .map(
                                        (t) => Text(
                                          '#$t',
                                          style: MemoirTypography.sans(
                                            color: colors.isDark
                                                ? colors.accent
                                                : colors.primaryText,
                                            size: 11.5,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          MemoirDateFormats.timeShort(entry.createdAtUtc),
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const MemoirDivider(opacity: 0.4),
              ],
            ),
          ),
      ],
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      width: 4.5,
      height: 4.5,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: MemoirTypography.sans(color: colors.mutedText, size: 12),
        ),
      ],
    );
  }
}

class _AgendaListView extends StatelessWidget {
  const _AgendaListView({
    required this.occasionsCount,
    required this.goalsCount,
  });

  final int occasionsCount;
  final int goalsCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: MemoirLayout.maxCollectionWidth,
        ),
        child: ListView(
          padding: MemoirLayout.pagePadding(context),
          children: [
            EditorialCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OccasionsScreen(),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.accentSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      LucideIcons300.sparkles,
                      size: 18,
                      color: colors.isDark ? colors.accent : colors.primaryText,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manage Occasions',
                          style: MemoirTypography.serif(
                            color: colors.primaryText,
                            size: 17,
                            weight: 500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          occasionsCount == 1
                              ? '1 occasion'
                              : '$occasionsCount occasions',
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons300.chevronRight,
                    size: 18,
                    color: colors.mutedText,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            EditorialCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const GoalsScreen(),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.accentSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      LucideIcons300.target,
                      size: 18,
                      color: colors.isDark ? colors.accent : colors.primaryText,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Manage Goals',
                          style: MemoirTypography.serif(
                            color: colors.primaryText,
                            size: 17,
                            weight: 500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          goalsCount == 1 ? '1 goal' : '$goalsCount goals',
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons300.chevronRight,
                    size: 18,
                    color: colors.mutedText,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
