import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:memoir/core/theme/memoir_colors.dart';
import 'package:memoir/core/theme/memoir_spacing.dart';
import 'package:memoir/core/theme/memoir_typography.dart';
import 'package:memoir/core/widgets/memoir_divider.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';
import 'package:memoir/security/lock/vault_controller.dart';

enum MemoirNavTab {
  home('Home', LucideIcons300.house),
  entries('Entries', LucideIcons300.bookOpen),
  calendar('Calendar', LucideIcons300.calendar),
  search('Search', LucideIcons300.search),
  settings('Settings', LucideIcons300.settings);

  const MemoirNavTab(this.label, this.icon);
  final String label;
  final IconData icon;

  static const List<MemoirNavTab> primaryTabs = [
    MemoirNavTab.home,
    MemoirNavTab.entries,
    MemoirNavTab.calendar,
    MemoirNavTab.settings,
  ];
}

/// Adaptive navigation shell:
/// - Android / narrow screens: understated bottom bar (Home, Journal, Calendar, Settings).
/// - Windows / wide screens: compact sidebar or icon rail (Home, Journal, Calendar, Search, Settings)
///   plus keyboard shortcuts (`Ctrl+N`, `Ctrl+F`, `Ctrl+Shift+L`).
class MemoirScaffold extends ConsumerWidget {
  const MemoirScaffold({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
    required this.onNewEntry,
    required this.child,
  });

  final MemoirNavTab currentTab;
  final ValueChanged<MemoirNavTab> onSelectTab;
  final VoidCallback onNewEntry;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMobile = MemoirLayout.isMobile(context);

    final body = isMobile
        ? _MobileShell(
            currentTab: currentTab,
            onSelectTab: onSelectTab,
            child: child,
          )
        : _DesktopShell(
            currentTab: currentTab,
            onSelectTab: onSelectTab,
            onNewEntry: onNewEntry,
            onLockNow: () => ref.read(vaultProvider.notifier).lock(),
            child: child,
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            onNewEntry,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            onSelectTab(MemoirNavTab.entries),
        const SingleActivator(
          LogicalKeyboardKey.keyL,
          control: true,
          shift: true,
        ): () => ref.read(vaultProvider.notifier).lock(),
      },
      child: Focus(
        autofocus: false,
        child: body,
      ),
    );
  }
}

class _MobileShell extends StatelessWidget {
  const _MobileShell({
    required this.currentTab,
    required this.onSelectTab,
    required this.child,
  });

  final MemoirNavTab currentTab;
  final ValueChanged<MemoirNavTab> onSelectTab;
  final Widget child;

  static const _mobileTabs = MemoirNavTab.primaryTabs;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    return Scaffold(
      body: SafeArea(bottom: false, child: child),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.background,
          border: Border(top: BorderSide(color: colors.divider, width: 0.8)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: _mobileTabs.map((tab) {
                final active = currentTab == tab ||
                    (currentTab == MemoirNavTab.search &&
                        tab == MemoirNavTab.entries);
                final isAndroidDark = colors.isDark &&
                    Theme.of(context).platform == TargetPlatform.android;
                final iconColor = active
                    ? (isAndroidDark
                        ? const Color(0xFFF7FBFD)
                        : (colors.isDark ? colors.accent : colors.primaryText))
                    : (isAndroidDark
                        ? const Color(0xFF708796)
                        : colors.mutedText);
                final labelColor = active
                    ? (isAndroidDark
                        ? const Color(0xFFF7FBFD)
                        : (colors.isDark ? colors.accent : colors.primaryText))
                    : (isAndroidDark
                        ? const Color(0xFF708796)
                        : colors.mutedText);
                return Expanded(
                  child: InkWell(
                    onTap: () => onSelectTab(tab),
                    splashColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: EdgeInsets.symmetric(
                            horizontal: isAndroidDark ? 14 : 0,
                            vertical: isAndroidDark ? 4 : 0,
                          ),
                          decoration: isAndroidDark && active
                              ? BoxDecoration(
                                  color: const Color(0xFF283A47),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: colors.accent.withValues(alpha: 0.7),
                                    width: 0.9,
                                  ),
                                )
                              : null,
                          child: Icon(tab.icon, size: 20, color: iconColor),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tab.label,
                          style: MemoirTypography.sans(
                            color: labelColor,
                            size: 11,
                            weight: active ? 600 : 400,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopShell extends StatelessWidget {
  const _DesktopShell({
    required this.currentTab,
    required this.onSelectTab,
    required this.onNewEntry,
    required this.onLockNow,
    required this.child,
  });

  final MemoirNavTab currentTab;
  final ValueChanged<MemoirNavTab> onSelectTab;
  final VoidCallback onNewEntry;
  final VoidCallback onLockNow;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final wide = MemoirLayout.isWideDesktop(context);
    final sidebarWidth =
        wide ? MemoirLayout.desktopSidebarWidth : MemoirLayout.compactRailWidth;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: sidebarWidth,
            color: colors.background,
            child: Column(
              crossAxisAlignment:
                  wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    wide ? 22 : 0,
                    24,
                    wide ? 16 : 0,
                    20,
                  ),
                  child: wide
                      ? Row(
                          children: [
                            const MemoirLogo(size: 28),
                            const SizedBox(width: 11),
                            Text(
                              'MEMOIR',
                              style: MemoirTypography.serif(
                                color: colors.primaryText,
                                size: 17,
                                weight: 500,
                                letterSpacing: 2.0,
                              ),
                            ),
                          ],
                        )
                      : const MemoirLogo(size: 30),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 12),
                  child: wide
                      ? SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: onNewEntry,
                            icon: Icon(
                              LucideIcons300.penLine,
                              size: 15,
                              color: colors.accent,
                            ),
                            label: const Text('New entry'),
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                            ),
                          ),
                        )
                      : Tooltip(
                          message: 'New entry (Ctrl+N)',
                          child: IconButton(
                            onPressed: onNewEntry,
                            icon: Icon(
                              LucideIcons300.penLine,
                              size: 19,
                              color: colors.accent,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 10),
                    children: MemoirNavTab.primaryTabs.map((tab) {
                      final active = currentTab == tab ||
                          (currentTab == MemoirNavTab.search &&
                              tab == MemoirNavTab.entries);
                      return _SidebarItem(
                        tab: tab,
                        active: active,
                        expanded: wide,
                        onTap: () => onSelectTab(tab),
                      );
                    }).toList(),
                  ),
                ),
                const MemoirDivider(opacity: 0.5),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? 14 : 10,
                    vertical: 14,
                  ),
                  child: wide
                      ? InkWell(
                          onTap: onLockNow,
                          borderRadius:
                              BorderRadius.circular(MemoirLayout.radiusSm),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons300.lock,
                                  size: 16,
                                  color: colors.mutedText,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Lock vault',
                                  style: MemoirTypography.sans(
                                    color: colors.mutedText,
                                    size: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Tooltip(
                          message: 'Lock vault (Ctrl+Shift+L)',
                          child: IconButton(
                            onPressed: onLockNow,
                            icon: Icon(
                              LucideIcons300.lock,
                              size: 18,
                              color: colors.mutedText,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: colors.divider.withValues(alpha: 0.65)),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.tab,
    required this.active,
    required this.expanded,
    required this.onTap,
  });

  final MemoirNavTab tab;
  final bool active;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.memoirColors;
    final fg = active ? colors.primaryText : colors.mutedText;
    final iconColor = active
        ? (colors.isDark ? colors.accent : colors.primaryText)
        : colors.mutedText;

    final item = Material(
      color: active ? colors.accentSubtle : Colors.transparent,
      borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
        hoverColor: colors.surface.withValues(alpha: 0.65),
        child: Container(
          decoration: active
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(MemoirLayout.radiusSm),
                  border: Border.all(
                    color: colors.accent.withValues(alpha: 0.65),
                    width: 0.9,
                  ),
                )
              : null,
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 12 : 0,
            vertical: 10,
          ),
          child: expanded
              ? Row(
                  children: [
                    Icon(tab.icon, size: 17, color: iconColor),
                    const SizedBox(width: 11),
                    Text(
                      tab.label,
                      style: MemoirTypography.sans(
                        color: fg,
                        size: 13.5,
                        weight: active ? 500 : 400,
                      ),
                    ),
                  ],
                )
              : Center(child: Icon(tab.icon, size: 19, color: iconColor)),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: expanded ? item : Tooltip(message: tab.label, child: item),
    );
  }
}
