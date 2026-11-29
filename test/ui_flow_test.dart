import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoir/app/di.dart';
import 'package:memoir/core/theme/memoir_theme.dart';
import 'package:memoir/domain/models/journal_entry.dart';
import 'package:memoir/features/calendar/calendar_screen.dart';
import 'package:memoir/features/home/home_screen.dart';
import 'package:memoir/features/search/search_screen.dart';
import 'package:memoir/security/crypto/crypto_engine.dart';
import 'package:memoir/security/crypto/key_envelope.dart';
import 'package:memoir/security/lock/vault_controller.dart';
import 'package:memoir/security/presentation/lock_screen.dart';
import 'package:memoir/security/presentation/onboarding_screen.dart';
import 'package:memoir/security/storage/biometric_service.dart';
import 'package:memoir/security/storage/secure_key_store.dart';

class _InMemoryKeyStore extends SecureKeyStore {
  KeyEnvelope? _env;
  int _autoLock = 5;
  String _theme = 'dark';

  @override
  Future<KeyEnvelope?> loadEnvelope() async => _env;

  @override
  Future<void> saveEnvelope(KeyEnvelope envelope) async => _env = envelope;

  @override
  Future<int> loadAutoLockMinutes() async => _autoLock;

  @override
  Future<void> saveAutoLockMinutes(int minutes) async => _autoLock = minutes;

  @override
  Future<String> loadThemeMode() async => _theme;

  @override
  Future<void> saveThemeMode(String mode) async => _theme = mode;

  @override
  Future<bool> isBiometricEnabled() async => false;
}

class _NoopBiometricService extends BiometricService {
  _NoopBiometricService(SecureKeyStore store, CryptoEngine crypto)
    : super(keyStore: store, crypto: crypto);

  @override
  Future<BiometricSupportStatus> checkSupport() async =>
      BiometricSupportStatus.unavailable;
}

void main() {
  testWidgets('Onboarding enforces password rules and recovery key confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = _InMemoryKeyStore();
    final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cryptoEngineProvider.overrideWithValue(crypto),
          secureKeyStoreProvider.overrideWithValue(store),
          biometricServiceProvider.overrideWithValue(
            _NoopBiometricService(store, crypto),
          ),
        ],
        child: MaterialApp(
          theme: MemoirTheme.dark(),
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MEMOIR'), findsOneWidget);
    await tester.ensureVisible(find.text('Create your private vault'));
    await tester.tap(find.text('Create your private vault'));
    await tester.pumpAndSettle();

    // Short password rejected
    await tester.enterText(find.byType(TextField).at(0), 'short');
    await tester.enterText(find.byType(TextField).at(1), 'short');
    await tester.tap(find.text('Generate recovery key'));
    await tester.pump();
    expect(
      find.text('Use at least 8 characters to protect your journal.'),
      findsOneWidget,
    );

    // Valid password generates recovery key inside Isolate.run
    await tester.enterText(find.byType(TextField).at(0), 'quiet-space-123');
    await tester.enterText(find.byType(TextField).at(1), 'quiet-space-123');
    await tester.tap(find.text('Generate recovery key'));
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      if (find.text('Save your recovery key').evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Save your recovery key'), findsOneWidget);
    final continueBtn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Continue to MEMOIR'),
    );
    expect(continueBtn.onPressed, isNull);
  });

  testWidgets('LockScreen shows no diary data and rejects wrong password', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = _InMemoryKeyStore();
    final crypto = CryptoEngine(kdfParams: KdfParams.fastTest);
    final created = await tester.runAsync(
      () => crypto.createVault(password: 'vault-secret-99'),
    );
    created!.session.dispose();
    await store.saveEnvelope(created.envelope);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cryptoEngineProvider.overrideWithValue(crypto),
          secureKeyStoreProvider.overrideWithValue(store),
          biometricServiceProvider.overrideWithValue(
            _NoopBiometricService(store, crypto),
          ),
        ],
        child: MaterialApp(
          theme: MemoirTheme.dark(),
          home: const LockScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your thoughts are yours alone.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'wrong-pw');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Unlock'));
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      if (find.text('Incorrect password.').evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Incorrect password.'), findsOneWidget);
  });

  testWidgets('HomeScreen, SearchScreen, and CalendarScreen render entries cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final sampleEntries = [
      JournalEntry(
        id: '1',
        entryDate: '2026-11-29',
        createdAtUtc: DateTime.utc(2026, 11, 29, 7, 0),
        updatedAtUtc: DateTime.utc(2026, 11, 29, 7, 0),
        title: 'Morning Stillness',
        bodyDeltaJson: '[{"insert":"Warm coffee by the window.\\n"}]',
        plainText: 'Warm coffee by the window.',
        tags: const ['Morning'],
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEntriesProvider.overrideWith((ref) => Stream.value(sampleEntries)),
        ],
        child: MaterialApp(
          theme: MemoirTheme.dark(),
          home: Scaffold(
            body: HomeScreen(
              onWriteNew: ({entryDate, useTemplate = false}) {},
              onOpenEntry: (_) {},
              onOpenCalendar: () {},
              onOpenSyncSettings: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Morning Stillness'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEntriesProvider.overrideWith((ref) => Stream.value(sampleEntries)),
        ],
        child: MaterialApp(
          theme: MemoirTheme.dark(),
          home: Scaffold(body: SearchScreen(onOpenEntry: (_) {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'coffee');
    await tester.pump();
    expect(find.text('Morning Stillness'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEntriesProvider.overrideWith((ref) => Stream.value(sampleEntries)),
        ],
        child: MaterialApp(
          theme: MemoirTheme.dark(),
          home: Scaffold(
            body: CalendarScreen(
              onOpenEntry: (_) {},
              onWriteForDate: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New entry'), findsOneWidget);
  });
}
