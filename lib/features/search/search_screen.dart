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

/// Private local search over decrypted titles, journal bodies, tags, and optional date range.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, required this.onOpenEntry});

  final void Function(JournalEntry entry) onOpenEntry;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _queryController = TextEditingController();
  String? _selectedTag;
  DateTimeRange? _dateRange;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _dateRange,
    );
    if (range != null && mounted) {
      setState(() => _dateRange = range);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final entries =
        ref.watch(activeEntriesProvider).value ?? const <JournalEntry>[];

    final allTags = <String>{};
    for (final e in entries) {
      allTags.addAll(e.tags);
    }
    final sortedTags = allTags.toList()..sort();

    final query = _queryController.text.trim().toLowerCase();
    final fromKey =
        _dateRange != null ? MemoirDateFormats.toDayKey(_dateRange!.start) : null;
    final toKey =
        _dateRange != null ? MemoirDateFormats.toDayKey(_dateRange!.end) : null;

    final results = entries.where((entry) {
      if (fromKey != null && entry.entryDate.compareTo(fromKey) < 0) {
        return false;
      }
      if (toKey != null && entry.entryDate.compareTo(toKey) > 0) {
        return false;
      }
      if (_selectedTag != null && !entry.tags.contains(_selectedTag)) {
        return false;
      }
      if (query.isEmpty) return true;
      return (entry.title ?? '').toLowerCase().contains(query) ||
          entry.plainText.toLowerCase().contains(query) ||
          entry.tags.any((t) => t.toLowerCase().contains(query));
    }).toList();

    final hasFilter =
        query.isNotEmpty || _selectedTag != null || _dateRange != null;

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: MemoirLayout.isMobile(context) ? 20 : 40,
          vertical: MemoirLayout.isMobile(context) ? 18 : 34,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: MemoirLayout.maxHomeWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Search',
                style: MemoirTypography.serif(
                  color: colors.primaryText,
                  size: 26,
                  weight: 500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Private local archive — nothing leaves your device.',
                style: MemoirTypography.sans(
                  color: colors.mutedText,
                  size: 12.5,
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _queryController,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search titles, reflections, or tags…',
                  prefixIcon: Icon(
                    LucideIcons300.search,
                    size: 18,
                    color: colors.mutedText,
                  ),
                  suffixIcon: hasFilter
                      ? IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _queryController.clear();
                            setState(() {
                              _selectedTag = null;
                              _dateRange = null;
                            });
                          },
                          icon: Icon(
                            LucideIcons300.x,
                            size: 17,
                            color: colors.mutedText,
                          ),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickDateRange,
                    icon: const Icon(LucideIcons300.calendar, size: 14),
                    label: Text(
                      _dateRange == null
                          ? 'Date range'
                          : '${MemoirDateFormats.shortMonthDay(_dateRange!.start)} – ${MemoirDateFormats.shortMonthDay(_dateRange!.end)}',
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                  ...sortedTags.map(
                    (tag) {
                      final selected = _selectedTag == tag;
                      return ChoiceChip(
                        label: Text('#$tag'),
                        selected: selected,
                        onSelected: (v) =>
                            setState(() => _selectedTag = v ? tag : null),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const MemoirDivider(opacity: 0.5),
              Expanded(
                child: !hasFilter
                    ? Center(
                        child: Text(
                          'Type a word, pick a date range, or select a tag.',
                          style: MemoirTypography.sans(
                            color: colors.mutedText,
                            size: 14,
                          ),
                        ),
                      )
                    : results.isEmpty
                        ? Center(
                            child: Text(
                              'No matching entries found.',
                              style: MemoirTypography.sans(
                                color: colors.mutedText,
                                size: 14,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: results.length,
                            separatorBuilder: (_, _) =>
                                const MemoirDivider(opacity: 0.4),
                            itemBuilder: (ctx, idx) {
                              final e = results[idx];
                              final date =
                                  MemoirDateFormats.fromDayKey(e.entryDate);
                              return InkWell(
                                onTap: () => widget.onOpenEntry(e),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                    horizontal: 4,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        MemoirDateFormats.monthDayYear(date),
                                        style: MemoirTypography.sans(
                                          color: colors.mutedText,
                                          size: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        e.displayTitle,
                                        style: MemoirTypography.serif(
                                          color: colors.primaryText,
                                          size: 17.5,
                                          weight: 500,
                                        ),
                                      ),
                                      if (e.previewText.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          e.previewText,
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
