import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memoir/core/theme/memoir_theme.dart';
import 'package:memoir/core/widgets/memoir_logo.dart';

void main() {
  testWidgets('MemoirLogo renders wordmark and tagline in dark theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: MemoirTheme.light(),
        darkTheme: MemoirTheme.dark(),
        themeMode: ThemeMode.dark,
        home: const Scaffold(
          body: Center(
            child: MemoirLogo(
              showWordmark: true,
              subtitle: 'Your quiet space.',
            ),
          ),
        ),
      ),
    );

    expect(find.text('MEMOIR'), findsOneWidget);
    expect(find.text('Your quiet space.'), findsOneWidget);
  });
}
