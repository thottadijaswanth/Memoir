import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memoir/core/theme/memoir_theme.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';
import 'package:memoir/core/widgets/memoir_scaffold.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/features/calendar/calendar_screen.dart';
import 'package:memoir/features/home/home_screen.dart';
import 'package:memoir/features/journal/timeline_screen.dart';
import 'package:memoir/features/journal/writing_screen.dart';
import 'package:memoir/features/search/search_screen.dart';
import 'package:memoir/features/settings/settings_screen.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/presentation/lock_screen.dart';
import 'package:memoir/security/presentation/onboarding_screen.dart';
import 'package:memoir/sync/backup/backup_service.dart';

/// Root application widget managing theme, lifecycle auto-lock, and security gate.
class MemoirApp extends ConsumerStatefulWidget {
  const MemoirApp({super.key});

  @override
  ConsumerState<MemoirApp> createState() => _MemoirAppState();
}

class _MemoirAppState extends ConsumerState<MemoirApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(vaultProvider.notifier).handleLifecycleChange(state);
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultProvider);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) =>
          ref.read(vaultProvider.notifier).recordUserActivity(),
      onPointerSignal: (_) =>
          ref.read(vaultProvider.notifier).recordUserActivity(),
      child: MaterialApp(
        title: 'MEMOIR',
        debugShowCheckedModeBanner: false,
        theme: MemoirTheme.light(),
        darkTheme: MemoirTheme.dark(),
        themeMode: vault.themeMode,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          FlutterQuillLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: switch (vault.status) {
          VaultStatus.loading => const _BootSplash(),
          VaultStatus.needsSetup => OnboardingScreen(
              onRestoreFromBackup: () => _restoreIntoFreshVault(context),
            ),
          VaultStatus.locked => const LockScreen(),
          VaultStatus.unlocked => const _UnlockedJournalHost(),
        },
      ),
    );
  }

  Future<void> _restoreIntoFreshVault(BuildContext context) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select MEMOIR Encrypted Backup',
      type: FileType.any,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!context.mounted) return;

    try {
      final envelope = BackupService.parseBackupEnvelope(bytes);
      await ref.read(vaultProvider.notifier).importEnvelope(envelope);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Vault keys imported. Unlock with your backup password, then import entries in Settings > Encrypted Backup.',
            ),
          ),
        );
      }
    } on BackupValidationException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }
}

class _BootSplash extends StatelessWidget {
  const _BootSplash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: MemoirLogo(size: 52, showWordmark: true),
      ),
    );
  }
}

class _UnlockedJournalHost extends StatefulWidget {
  const _UnlockedJournalHost();

  @override
  State<_UnlockedJournalHost> createState() => _UnlockedJournalHostState();
}

class _UnlockedJournalHostState extends State<_UnlockedJournalHost> {
  MemoirNavTab _currentTab = MemoirNavTab.home;

  void _openWriter({
    JournalEntry? entry,
    String? entryDate,
    bool useTemplate = false,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WritingScreen(
          existingEntry: entry,
          initialDateKey: entryDate,
          applyDailyTemplate: useTemplate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // We always handle back ourselves
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_currentTab != MemoirNavTab.home) {
          // Any non-Home tab: go to Home, don't exit
          setState(() => _currentTab = MemoirNavTab.home);
          return;
        }
        // Already on Home: show a subtle exit confirmation
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Leave MEMOIR?'),
            content: const Text('Your entries are saved and encrypted.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Stay'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Exit'),
              ),
            ],
          ),
        );
        if (shouldExit == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: MemoirScaffold(
      currentTab: _currentTab,
      onSelectTab: (tab) => setState(() => _currentTab = tab),
      onNewEntry: () => _openWriter(),
      child: IndexedStack(
        index: _currentTab.index,
        children: [
          HomeScreen(
            onWriteNew: ({entryDate, useTemplate = false}) => _openWriter(
              entryDate: entryDate,
              useTemplate: useTemplate,
            ),
            onOpenEntry: (entry) => _openWriter(entry: entry),
            onOpenCalendar: () =>
                setState(() => _currentTab = MemoirNavTab.calendar),
            onOpenSyncSettings: () =>
                setState(() => _currentTab = MemoirNavTab.settings),
            onOpenSearch: () =>
                setState(() => _currentTab = MemoirNavTab.search),
            onOpenEntries: () =>
                setState(() => _currentTab = MemoirNavTab.entries),
          ),
          TimelineScreen(
            onOpenEntry: (entry) => _openWriter(entry: entry),
            onWriteNew: () => _openWriter(),
            onOpenSearch: () =>
                setState(() => _currentTab = MemoirNavTab.search),
          ),
          CalendarScreen(
            onOpenEntry: (entry) => _openWriter(entry: entry),
            onWriteForDate: (dateKey) => _openWriter(entryDate: dateKey),
          ),
          SearchScreen(
            onOpenEntry: (entry) => _openWriter(entry: entry),
          ),
          const SettingsScreen(),
        ],
      ),
    ), // MemoirScaffold
    ); // PopScope
  }
}