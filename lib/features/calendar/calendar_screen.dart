import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/utils/date_formats.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/domain/models/journal_entry.dart';

/// Minimal monthly & yearly calendar with subtle entry indicators and multi-entry support.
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month, 1);
    _selectedDateKey = MemoirDateFormats.toDayKey(now);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta, 1);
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
    final entries = ref.watch(activeEntriesProvider).value ?? const <JournalEntry>[];

    final countsByDay = <String, int>{};
    for (final e in entries) {
      countsByDay[e.entryDate] = (countsByDay[e.entryDate] ?? 0) + 1;
    }

    final dayEntries =
        entries.where((e) => e.entryDate == _selectedDateKey).toList();
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final calendarPanel = _buildCalendarGrid(colors, countsByDay);
    final dayPanel = _buildSelectedDayPanel(colors, dayEntries);

    if (isWide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 5,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: calendarPanel,
              ),
            ),
            const SizedBox(width: 40),
            Expanded(flex: 5, child: dayPanel),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          calendarPanel,
          const SizedBox(height: 24),
          const MemoirDivider(opacity: 0.55),
          const SizedBox(height: 18),
          dayPanel,
        ],
      ),
    );
  }

  Widget _buildCalendarGrid(MemoirColors colors, Map<String, int> countsByDay) {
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
                    size: 24,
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
        const SizedBox(height: 18),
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
            final hasEntries = (countsByDay[key] ?? 0) > 0;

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
                          ? Border.all(color: colors.divider)
                          : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: MemoirTypography.sans(
                        color: isSelected
                            ? colors.accent
                            : isToday
                                ? colors.primaryText
                                : colors.secondaryText,
                        size: 13.5,
                        weight: isSelected || isToday ? 600 : 400,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      width: 4.5,
                      height: 4.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasEntries ? colors.accent : Colors.transparent,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSelectedDayPanel(
    MemoirColors colors,
    List<JournalEntry> dayEntries,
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
        const SizedBox(height: 16),
        if (dayEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'No entries written for this day.',
              style: MemoirTypography.sans(color: colors.mutedText, size: 14),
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
