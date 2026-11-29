import 'package:material_ui/material_ui.dart';

/// Spacing, radius, breakpoint, and layout constants for MEMOIR.
abstract final class MemoirLayout {
  // Spacing scale
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;

  // Radii
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusPill = 999;

  // Icon sizes
  static const double iconSm = 16;
  static const double iconMd = 19;
  static const double iconLg = 22;

  // Content width constraints
  static const double maxWritingWidth = 680;
  static const double maxReadingWidth = 660;
  static const double maxHomeWidth = 680;
  static const double maxSettingsWidth = 640;
  static const double maxAuthWidth = 420;
  static const double timelineMasterWidth = 340;
  static const double desktopSidebarWidth = 216;
  static const double compactRailWidth = 72;

  // Responsive breakpoints
  static const double mobileBreakpoint = 680;
  static const double wideDesktopBreakpoint = 1040;

  // Motion durations
  static const Duration fastDuration = Duration(milliseconds: 140);
  static const Duration mediumDuration = Duration(milliseconds: 220);
  static const Duration gentleDuration = Duration(milliseconds: 320);

  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < mobileBreakpoint;

  static bool isWideDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideDesktopBreakpoint;

  static Duration motionDuration(
    BuildContext context,
    Duration standard,
  ) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return disableAnimations ? Duration.zero : standard;
  }
}
