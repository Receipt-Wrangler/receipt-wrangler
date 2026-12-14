import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/models/auth_model.dart';
import 'package:receipt_wrangler_mobile/models/loading_model.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';
import 'package:receipt_wrangler_mobile/utils/bottom_sheet.dart';

/// `showFullscreenBottomSheet` paints its app bar in the sheet's own surface.
///
/// Without that, dark reads as three bands -- the sheet behind the drag
/// handle, the page-chrome `#0F172A` the dark app bar theme names, then the
/// sheet again under it. Light must not move: its app bar already resolved to
/// `surface` at rest and M3's `surfaceContainer` once content scrolls under.
void main() {
  Future<void> openSheet(WidgetTester tester, ThemeData theme) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthModel>(create: (_) => AuthModel()),
          ChangeNotifierProvider<LoadingModel>(create: (_) => LoadingModel()),
        ],
        child: MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) {
              captured = context;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      ),
    );

    showFullscreenBottomSheet(captured, const SizedBox(height: 3000), 'Sheet');
    await tester.pumpAndSettle();
  }

  Color appBarFill(WidgetTester tester) =>
      tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byType(AppBar),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color!;

  Future<void> scrollUnder(WidgetTester tester) async {
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, theme) in [
    ('light', buildAppTheme()),
    ('dark', buildAppDarkTheme()),
  ]) {
    testWidgets('$name: the app bar is the sheet surface at rest', (
      tester,
    ) async {
      await openSheet(tester, theme);

      expect(appBarFill(tester), theme.colorScheme.surface);
      expect(
        appBarFill(tester),
        theme.bottomSheetTheme.backgroundColor,
        reason: 'drag handle, bar and body read as one layer',
      );
    });

    testWidgets('$name: scrolled-under keeps M3 surfaceContainer', (
      tester,
    ) async {
      await openSheet(tester, theme);
      await scrollUnder(tester);

      expect(appBarFill(tester), theme.colorScheme.surfaceContainer);
    });
  }

  testWidgets('light is unchanged: white at rest', (tester) async {
    await openSheet(tester, buildAppTheme());

    expect(appBarFill(tester), Colors.white);
  });
}
